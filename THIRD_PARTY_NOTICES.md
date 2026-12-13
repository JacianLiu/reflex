# Third-party notices

Reflex continues Outblock's [VibeKey](https://github.com/Outblock/vibekey/tree/d21675da6b4cf82aad923664162b1350c115f62f) under the MIT license. The root LICENSE contains its original notice.

The helper's read-only USB lifecycle and discovery are adapted from [MicShift](https://github.com/dvnkshl/MicShift/tree/aa91dceee46bebfafd1311c9e9f8658c4b654b1f), MIT, Copyright (c) 2026 Devan Koshal. See Vendor/MicShift-LICENSE.

The USB protocol decoder and reference transport under Vendor/dji-mic-control come from [ShadowBitBasher/DJI-Mic-Control](https://github.com/ShadowBitBasher/DJI-Mic-Control/tree/9ba76880807a71d4eaba74c785dbee186a98f43b), release 1.1.0. It is distributed under the Unlicense. Its original LICENSE and PROTOCOL.md are included with the source. The app links the decoder via the Rust helper. Reflex has no device-setting write command.

The helper uses the crates pinned by Cargo.lock. Their license texts and the dependency/license index ship in the app under Contents/Resources/Licenses/Rust. The device transport uses nusb 0.1.14 under MIT or Apache-2.0. The build collects notices for the exact macOS helper dependency graph.

[MicTrigger](https://github.com/josh-vincent/dji-mic-mini/tree/e00f7183c513b889d3da06692dec8696a505ed9c) was reviewed for behavior and local configuration formats. Reflex implements these independently.
