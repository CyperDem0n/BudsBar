import Foundation

/// `BudsBar --selftest` drives every setter the UI uses, re-reads the earbuds after each one,
/// reports whether the change took, and puts everything back the way it was.
enum SelfTest {
    static func run() {
        setvbuf(stdout, nil, _IONBF, 0)
        let buds = Buds()
        buds.start()
        wait(10)
        guard buds.phase == .connected else { print("NOT CONNECTED: \(buds.phase)"); return }
        if buds.leftInEar != true || buds.rightInEar != true {
            print("NOTE  The earbuds are not both in your ears. Out of the ear they keep noise control on its")
            print("      automatic level, so the fixed-level steps below will fail. Wear them for a full pass.")
        }
        var failures = 0

        func step(_ name: String, _ action: () -> Void, _ check: () -> Bool) {
            action()
            wait(1.6)
            buds.refresh()          // independent read of everything
            wait(3.2)
            let ok = check()
            if !ok { failures += 1 }
            print("\(ok ? "PASS" : "FAIL")  \(name)")
        }

        // Noise control
        let mode0 = buds.noiseMode ?? .cancelling, level0 = buds.noiseLevel ?? 0
        step("noise: off", { buds.setNoiseMode(.off) }, { buds.noiseMode == .off })
        step("noise: awareness", { buds.setNoiseMode(.awareness) }, { buds.noiseMode == .awareness })
        for c in NoiseMode.awareness.levels {
            step("awareness level: \(c.title)", { buds.setNoiseLevel(c.code) }, { buds.noiseLevel == c.code })
        }
        for v in [8, 2, buds.awarenessStrength ?? 5] {
            step("awareness strength: \(v)", { buds.setAwarenessStrength(v) }, { buds.awarenessStrength == v })
        }
        step("noise: cancelling", { buds.setNoiseMode(.cancelling) }, { buds.noiseMode == .cancelling })
        for c in NoiseMode.cancelling.levels {
            step("cancelling level: \(c.title)", { buds.setNoiseLevel(c.code) }, { buds.noiseLevel == c.code })
        }
        step("noise: restore", { buds.setNoiseMode(mode0); if mode0 != .off { buds.setNoiseLevel(level0) } },
             { buds.noiseMode == mode0 && (mode0 == .off || buds.noiseLevel == level0) })

        // Toggles
        func toggle(_ name: String, _ get: @escaping () -> Bool?, _ set: @escaping (Bool) -> Void) {
            guard let v0 = get() else { failures += 1; print("FAIL  \(name): never read"); return }
            step("\(name): \(!v0)", { set(!v0) }, { get() == !v0 })
            step("\(name): restore \(v0)", { set(v0) }, { get() == v0 })
        }
        toggle("auto pause", { buds.autoPause }, buds.setAutoPause)
        toggle("cancel in one ear", { buds.features[.cancelInOneEar] }, { buds.setFeature(.cancelInOneEar, $0) })
        toggle("conversation awareness", { buds.features[.conversationAwareness] }, { buds.setFeature(.conversationAwareness, $0) })
        toggle("smart charge", { buds.features[.smartCharge] }, { buds.setFeature(.smartCharge, $0) })
        toggle("head control", { buds.features[.headControl] }, { buds.setFeature(.headControl, $0) })
        if let nod = buds.headNod, let shake = buds.headShake {
            step("head nod: none", { buds.setHeadNod(0) }, { buds.headNod == 0 })
            step("head shake: none", { buds.setHeadShake(0) }, { buds.headShake == 0 })
            step("head: restore", { buds.setHeadNod(nod); buds.setHeadShake(shake) },
                 { buds.headNod == nod && buds.headShake == shake })
        }
        if let tip = buds.tipType {
            step("tip type: memory foam", { buds.setTipType(2) }, { buds.tipType == 2 })
            step("tip type: silicone", { buds.setTipType(1) }, { buds.tipType == 1 })
            step("tip type: restore", { buds.setTipType(tip) }, { buds.tipType == tip })
        }
        if let on = buds.caseToneOn, let volume = buds.caseVolume {
            step("case tone: on, volume 10", { buds.setCaseTone(on: true, volume: 10) },
                 { buds.caseToneOn == true && buds.caseVolume == 10 })
            step("case tone: restore", { buds.setCaseTone(on: on, volume: volume) },
                 { buds.caseToneOn == on && buds.caseVolume == volume })
        }
        toggle("adaptive volume", { buds.features[.adaptiveVolume] }, { buds.setFeature(.adaptiveVolume, $0) })
        toggle("prefer quality", { buds.preferQuality }, buds.setPreferQuality)
        toggle("low latency", { buds.lowLatency }, buds.setLowLatency)
        toggle("dual connect", { buds.dualConnect }, buds.setDualConnect)

        // Spatial audio
        let sm0 = buds.spatialMode ?? 0, se0 = buds.spatialEffect ?? 0
        for c in Buds.spatialModes where c.code != 0 {
            step("spatial mode: \(c.title)", { buds.setSpatialMode(c.code) }, { buds.spatialMode == c.code })
        }
        for c in Buds.spatialEffects.reversed() {
            step("spatial effect: \(c.title)", { buds.setSpatialEffect(c.code) }, { buds.spatialEffect == c.code })
        }
        step("spatial: restore", { buds.setSpatialEffect(se0); buds.setSpatialMode(sm0) },
             { buds.spatialMode == sm0 && buds.spatialEffect == se0 })

        // Equalizer
        let eq0 = buds.eqCurrent ?? 5
        for id in buds.eqBuiltIn {
            step("eq: \(EQ.name(id))", { buds.selectEQ(id) }, { buds.eqCurrent == id })
        }
        let customBefore = buds.eqCustom.count
        step("eq: create custom", { buds.createCustomEQ() },
             { buds.eqCustom.count == customBefore + 1 && buds.eqCurrent == buds.eqCustom.last?.id })
        if var eq = buds.eqCustom.last, buds.eqCustom.count == customBefore + 1 {
            eq.bands = [60, 40, 20, 0, -20, -40, -60, 0, 25, 5]
            eq.name = "Self test"
            step("eq: edit custom bands and name", { buds.updateCustomEQ(eq) },
                 { buds.eqCustom.last == eq && buds.eqCurrent == eq.id })
            step("eq: leave custom", { buds.selectEQ(5) }, { buds.eqCurrent == 5 })
            step("eq: reselect custom", { buds.selectEQ(eq.id) }, { buds.eqCurrent == eq.id })
            step("eq: delete custom", { buds.deleteCustomEQ(eq) }, { buds.eqCustom.count == customBefore })
        }
        step("eq: restore", { buds.selectEQ(eq0) }, { buds.eqCurrent == eq0 })

        // Gestures: every choice of every gesture, then back
        for g in Gesture.allCases {
            guard let v0 = buds.gestures[g] else { failures += 1; print("FAIL  gesture \(g.rawValue): never read"); continue }
            for c in g.choices where c.code != v0 {
                step("gesture \(g.rawValue): \(c.title)", { buds.setGesture(g, c.code) }, { buds.gestures[g] == c.code })
            }
            step("gesture \(g.rawValue): restore", { buds.setGesture(g, v0) }, { buds.gestures[g] == v0 })
        }

        let unanswered = buds.log.lines.filter { $0.contains("No answer") }
        print("\n\(failures) failed. \(unanswered.count) requests went unanswered.")
        unanswered.forEach { print("  " + $0) }
    }

    /// `BudsBar --gesture <name> <code>` sets one gesture the way the Gestures pane does, then exits.
    static func setGesture(_ name: String, _ code: Int) {
        guard let gesture = Gesture(rawValue: name) else { print("Unknown gesture \(name)"); return }
        let buds = Buds()
        buds.start()
        wait(8)
        buds.setGesture(gesture, code)
        wait(2.5)
        print(buds.gestures.map { "\($0.key.rawValue)=\($0.value)" }.sorted().joined(separator: " "))
    }

    private static func wait(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }
}

/// `BudsBar --intents` runs every Shortcuts action against the earbuds and puts things back.
enum IntentTest {
    static func run() {
        Task { @MainActor in
            var failed = 0
            func report(_ name: String, _ ok: Bool) {
                print("\(ok ? "PASS" : "FAIL")  \(name)")
                if !ok { failed += 1 }
            }
            do {
                let battery = try await GetBatteryIntent().perform()
                let buds = Buds.shared
                report("battery: \(battery.value ?? -1)%", (battery.value ?? 0) > 0 && battery.value == buds.battery.lowest)

                let mode = buds.noiseMode ?? .off, level = buds.noiseLevel
                for option in [NoiseModeOption.awareness, .cancelling, .off] {
                    let intent = SetNoiseControlIntent()
                    intent.mode = option
                    _ = try await intent.perform()
                    buds.refresh()
                    try await Task.sleep(for: .seconds(2))
                    report("noise control: \(option.rawValue)", buds.noiseMode == option.mode)
                }
                buds.setNoiseMode(.cancelling)
                try await Task.sleep(for: .seconds(1))
                let toggled = try await ToggleNoiseControlIntent().perform()
                buds.refresh()
                try await Task.sleep(for: .seconds(2))
                report("switch cancelling to awareness", toggled.value == .awareness && buds.noiseMode == .awareness)
                buds.setNoiseMode(mode)
                try await Task.sleep(for: .seconds(1))
                if let level, mode != .off { buds.setNoiseLevel(level) }

                let presets = try await EQPresetQuery().suggestedEntities()
                report("equalizer presets listed: \(presets.count)", presets.count == buds.eqBuiltIn.count + buds.eqCustom.count)
                if let original = buds.eqCurrent, let other = presets.first(where: { $0.id != Int(original) }) {
                    let intent = SetEqualizerIntent()
                    intent.preset = other
                    _ = try await intent.perform()
                    buds.refresh()
                    try await Task.sleep(for: .seconds(2))
                    report("equalizer: \(other.name)", buds.eqCurrent == UInt8(other.id))
                    buds.selectEQ(original)
                }

                if let original = buds.spatialMode {
                    let option: SpatialOption = original == 2 ? .off : .fixed
                    let intent = SetSpatialAudioIntent()
                    intent.mode = option
                    _ = try await intent.perform()
                    buds.refresh()
                    try await Task.sleep(for: .seconds(2))
                    report("spatial audio: \(option.rawValue)", buds.spatialMode == option.code)
                    buds.setSpatialMode(original)
                }
                try await Task.sleep(for: .seconds(2))
                buds.refresh()
                try await Task.sleep(for: .seconds(2))
                print("restored: noise \(String(describing: buds.noiseMode)) level \(String(describing: buds.noiseLevel)), eq \(String(describing: buds.eqCurrent)), spatial \(String(describing: buds.spatialMode))")
            } catch {
                report("stopped: \(error)", false)
            }
            print("\(failed) failed.")
            exit(failed == 0 ? 0 : 1)
        }
        RunLoop.main.run()
    }
}
