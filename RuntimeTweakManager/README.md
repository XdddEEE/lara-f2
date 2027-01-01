# Runtime Tweak Manager core

This Swift Package contains an app-owned service API and an actor-isolated mock runtime. It is a standalone application core with simulated runtime behavior, not a functional jailbreak or device tweak engine.

The mock service does not access or modify system preferences, kernel memory, process state, or privileged APIs. Its receipts and progress messages identify simulated work and explicitly state that the device was not changed. The default target, iPhone18,1 / iOS 27.0.1 / build 24A446, is unverified; selecting it does not establish compatibility.

Catalog entries are descriptive metadata only. They are separate from operation implementations. DEBUG builds may configure mock failure behavior for development and tests; that control changes only in-memory mock behavior.

Run package tests on a machine with a Swift toolchain using `swift test` from this directory. This repository environment is Windows, and Swift/Xcode availability may limit validation. No real device backend is included.
