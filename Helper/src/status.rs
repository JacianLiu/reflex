// Read-only receiver loop adapted from MicShift and DJI Mic Control.
// See THIRD_PARTY_NOTICES.md for the fixed upstream versions and licenses.
use std::io::{self, Write};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant};

use futures_lite::future;
use nusb::transfer::{Direction, EndpointType, RequestBuffer};
use nusb::DeviceInfo;
use protocol::{model_for_usb, packet, DeviceModel, DeviceStatus};
use serde::Serialize;

const LIVE_WINDOW: Duration = Duration::from_millis(1500);
const RETRY: Duration = Duration::from_secs(2);
const WATCHDOG: Duration = Duration::from_secs(30);

#[derive(Clone, Default)]
struct Sample {
    status: Option<DeviceStatus>,
    last_link: Option<Instant>,
    ended: bool,
}

fn decode(sample: &mut Sample, model: &dyn DeviceModel, frame: &[u8], now: Instant) {
    if frame.len() < 12 || frame[0] != packet::SOF || frame[1] as usize != frame.len()
        || frame[2] != 4 {
        return;
    }
    let dialect = match packet::heartbeat_dialect(frame) {
        Some(dialect) => dialect,
        None => return,
    };
    let link = match dialect {
        packet::Dialect::V1 => true,
        packet::Dialect::V2 => matches!(frame.len(), 54 | 86 | 118),
    };
    if !link && sample.status.as_ref().and_then(|s| s.protocol_version) != Some(2) {
        // Keep the v2 identity/level updates separate from link confirmation.
        return;
    }
    let previous = sample.status.clone().unwrap_or_else(|| DeviceStatus::disconnected(model.id()));
    if let Some(status) = model.decode(&previous, frame) {
        sample.status = Some(status);
        if link {
            sample.last_link = Some(now);
        }
    }
}

#[derive(Serialize)]
struct Transmitter {
    slot: usize,
    charging: Option<bool>,
    battery: Option<u8>,
    level: Option<u8>,
}

#[derive(Serialize)]
struct Snapshot {
    schema_version: u8,
    receiver_present: bool,
    health: &'static str,
    protocol_version: Option<u8>,
    status_age_ms: Option<u128>,
    firmware: Option<String>,
    model: Option<String>,
    transmitters: Vec<Transmitter>,
}

fn snapshot(present: bool, failure: &'static str, sample: &Sample) -> Snapshot {
    let age = sample.last_link.map(|at| at.elapsed());
    let status = sample.status.as_ref();
    let healthy = present && !sample.ended && age.is_some_and(|age| age <= LIVE_WINDOW);
    Snapshot {
        schema_version: 1,
        receiver_present: present,
        health: if !present { "absent" }
            else if sample.ended { "accessFailed" }
            else if healthy { "healthy" }
            else if age.is_some() { "stale" }
            else { failure },
        protocol_version: status.and_then(|s| s.protocol_version),
        status_age_ms: age.map(|age| age.as_millis()),
        firmware: status.and_then(|s| s.rx.as_ref()?.firmware.map(|f| f.to_string())),
        // The audited protocol labels transmitters individually. Leave receiver
        // generation unset unless a future decoder exposes its actual product.
        model: None,
        transmitters: status.filter(|_| healthy).map(|status| status.tx.iter().enumerate()
            .filter_map(|(index, tx)| tx.as_ref().map(|tx| Transmitter {
                slot: index + 1,
                charging: if status.protocol_version == Some(2) { tx.charging } else { None },
                battery: tx.battery.filter(|value| (1..=7).contains(value)),
                level: tx.level,
            })).collect()).unwrap_or_default(),
    }
}

fn start(info: DeviceInfo, model: &'static dyn DeviceModel) -> Result<Arc<Mutex<Sample>>, &'static str> {
    let device = info.open().map_err(|_| "accessFailed")?;
    let config = device.active_configuration().map_err(|_| "unsupported")?;
    let found = config.interfaces().any(|group| group.alt_settings().any(|alternate|
        alternate.alternate_setting() == 0 && alternate.interface_number() == model.interface()
            && alternate.class() == 0xff && alternate.endpoints().any(|ep|
                ep.address() == model.bulk_in() && ep.direction() == Direction::In
                    && ep.transfer_type() == EndpointType::Bulk)));
    if !found { return Err("unsupported"); }
    let interface = device.claim_interface(model.interface()).map_err(|_| "accessFailed")?;
    let sample = Arc::new(Mutex::new(Sample::default()));
    let shared = sample.clone();
    thread::spawn(move || {
        let mut buf = Vec::with_capacity(1024);
        loop {
            let comp = future::block_on(interface.bulk_in(model.bulk_in(), RequestBuffer::new(512)));
            if comp.status.is_err() { break; }
            if comp.data.is_empty() {
                thread::sleep(Duration::from_millis(20));
                continue;
            }
            buf.extend_from_slice(&comp.data);
            while let Some(frame) = packet::take_frame(&mut buf) {
                decode(&mut shared.lock().unwrap(), model, &frame, Instant::now());
            }
        }
        shared.lock().unwrap().ended = true;
    });
    Ok(sample)
}

pub fn monitor(registry_id: u64) -> Result<(), Box<dyn std::error::Error>> {
    let parent = unsafe { libc::getppid() };
    let hotplug = Arc::new(AtomicBool::new(true));
    if let Ok(watch) = nusb::watch_devices() {
        let hotplug = hotplug.clone();
        thread::spawn(move || {
            for _ in futures_lite::stream::block_on(watch) { hotplug.store(true, Ordering::Release); }
        });
    }
    let mut sample: Option<Arc<Mutex<Sample>>> = None;
    let mut started = Instant::now();
    let mut scan_at = Instant::now();
    let mut emit_at = Instant::now();
    let mut present = false;
    let mut failure = "probing";
    let mut last_shape = String::new();

    while unsafe { libc::getppid() } == parent && parent > 1 {
        let now = Instant::now();
        if hotplug.swap(false, Ordering::AcqRel) || now >= scan_at {
            let info = nusb::list_devices()?.find(|d| d.registry_entry_id() == registry_id
                && d.vendor_id() == 0x2ca3 && d.product_id() == 0x4011);
            present = info.is_some();
            if !present || sample.as_ref().is_some_and(|sample| sample.lock().unwrap().ended) {
                sample = None;
            }
            if let Some(info) = info {
                if sample.is_none() {
                    let model = model_for_usb(info.vendor_id(), info.product_id()).ok_or("Unknown USB device")?;
                    match start(info, model) {
                        Ok(active) => { sample = Some(active); started = now; failure = "probing"; }
                        Err(reason) => failure = reason,
                    }
                }
            }
            scan_at = now + if sample.is_some() { WATCHDOG } else { RETRY };
        }
        let state = sample.as_ref().map(|s| s.lock().unwrap().clone()).unwrap_or_default();
        if state.ended { scan_at = scan_at.min(now + RETRY); }
        let reason = if failure == "probing" && now.duration_since(started) >= RETRY { "unsupported" } else { failure };
        let mut value = snapshot(present, reason, &state);
        let age = value.status_age_ms.take();
        let levels: Vec<_> = value.transmitters.iter_mut().map(|tx| tx.level.take()).collect();
        let shape = serde_json::to_string(&value)?;
        if shape != last_shape || now >= emit_at {
            for (tx, level) in value.transmitters.iter_mut().zip(levels) { tx.level = level; }
            value.status_age_ms = age;
            println!("{}", serde_json::to_string(&value)?);
            io::stdout().flush()?;
            last_shape = shape;
            emit_at = now + Duration::from_secs(1);
        }
        if !present { break; }
        thread::sleep(Duration::from_millis(100));
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn frame(mask: u8, slots: &[(u8, u8)]) -> Vec<u8> {
        let mut f = vec![0; 54 + 32 * slots.len()];
        f[0] = 0x55;
        f[1] = f.len() as u8;
        f[2] = 4;
        f[9..12].copy_from_slice(&[0x5b, 3, 3]);
        f[44] = mask;
        for (index, (unit, gauge)) in slots.iter().enumerate() {
            f[53 + 32 * index] = *unit;
            f[59 + 32 * index] = *gauge;
        }
        f
    }

    #[test]
    fn independent_transmitters_and_expiry() {
        let mut s = Sample::default();
        let m = model_for_usb(0x2ca3, 0x4011).unwrap();
        decode(&mut s, m, &frame(3, &[(1, 2 | 6 << 2), (2, 1 << 2)]), Instant::now());
        let snap = snapshot(true, "probing", &s);
        assert_eq!(snap.protocol_version, Some(2));
        assert_eq!(snap.transmitters[0].charging, Some(true));
        assert_eq!(snap.transmitters[0].battery, Some(6));
        assert_eq!(snap.transmitters[1].charging, Some(false));
        assert_eq!(snap.transmitters[1].battery, Some(1));
        s.last_link = Some(Instant::now() - LIVE_WINDOW - Duration::from_millis(5));
        assert_eq!(snapshot(true, "probing", &s).health, "stale");
        decode(&mut s, m, &frame(0, &[]), Instant::now());
        assert!(snapshot(true, "probing", &s).transmitters.is_empty());
    }

    #[test]
    fn truncated_and_unknown_input_cannot_publish_link() {
        let m = model_for_usb(0x2ca3, 0x4011).unwrap();
        let mut s = Sample::default();
        let mut bytes = frame(0, &[]);
        for end in 0..bytes.len() {
            decode(&mut s, m, &bytes[..end], Instant::now());
        }
        bytes[11] = 0x7f;
        decode(&mut s, m, &bytes, Instant::now());
        assert!(s.last_link.is_none());
    }
}
