import Network
import XCTest

final class PilotUITests: XCTestCase {
    func testVulnerableHourReminder() {
        let app = XCUIApplication()
        app.launchArguments = ["-homeIntroductionComplete", "YES", "-introAccountPending", "NO"]
        app.launch()
        enterHomeIfNeeded(app)
        app.buttons["Settings"].tap()
        app.buttons["Vulnerable hours"].tap()
        let add = app.buttons["Add reminder"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        add.tap()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons["Allow"]
        if allow.waitForExistence(timeout: 4) { allow.tap() }
        let remove = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Remove Every day'")).firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        add.tap()
        XCTAssertTrue(app.staticTexts["A reminder already covers this time."].waitForExistence(timeout: 4))
        remove.tap()
        XCTAssertFalse(remove.exists)
    }

    func testDailyReminder() {
        let app = XCUIApplication()
        app.launchArguments = ["-homeIntroductionComplete", "YES", "-introAccountPending", "NO"]
        app.launch()
        enterHomeIfNeeded(app)
        app.buttons["Settings"].tap()
        let schedule = app.buttons["Schedule daily reminder"]
        let stop = app.buttons["Turn off daily reminder"]
        XCTAssertTrue(schedule.waitForExistence(timeout: 5))
        schedule.tap()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons["Allow"]
        if allow.waitForExistence(timeout: 4) { allow.tap() }
        XCTAssertTrue(stop.waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        app.buttons["Settings"].tap()
        XCTAssertTrue(stop.waitForExistence(timeout: 5))
        stop.tap()
        XCTAssertTrue(schedule.waitForExistence(timeout: 4))
    }

    func testDisabledDNSLeadsToBackupFilter() {
        let app = XCUIApplication()
        app.launchArguments = ["-homeIntroductionComplete", "YES", "-introAccountPending", "NO", "-simulateDNSOff"]
        app.launch()
        enterHomeIfNeeded(app)
        app.buttons["Review protection"].tap()
        app.buttons["backupFilter"].tap()
        XCTAssertTrue(app.buttons["Ask someone to help"].waitForExistence(timeout: 4))
        let web = app.switches["I turned on Limit Adult Websites"]
        XCTAssertTrue(web.waitForExistence(timeout: 4))
        if web.value as? String != "1" {
            web.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        }
        XCTAssertEqual(web.value as? String, "1")
        app.navigationBars.buttons.firstMatch.tap()
        app.swipeUp()
        let status = app.descendants(matching: .any)["backupStatus"]
        XCTAssertTrue(status.waitForExistence(timeout: 4))
        XCTAssertEqual(status.value as? String, "You confirmed")
    }

    func testReachOutWithoutPartner() {
        let app = XCUIApplication()
        app.launchArguments = ["-homeIntroductionComplete", "YES", "-introAccountPending", "NO"]
        app.launch()
        enterHomeIfNeeded(app)
        app.buttons["I need support now"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Can you call me now'")).firstMatch.waitForExistence(timeout: 4))
        app.buttons["I slipped"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'I had a setback'")).firstMatch.exists)
        XCTAssertTrue(app.buttons["Choose someone to message"].isEnabled)
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Check in"].waitForExistence(timeout: 3))
    }

    func testSwipeBetweenOfflineVerses() {
        let app = XCUIApplication()
        app.launchArguments = ["-homeIntroductionComplete", "YES", "-introAccountPending", "NO",
                               "-reader.live", "NO", "-readingVerse", "1"]
        app.launch()
        app.tabBars.buttons["Read"].tap()
        let first = app.staticTexts["Psalm 23:1 · KJV"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertTrue(first.isHittable)
        app.swipeUp()
        let second = app.staticTexts["Psalm 23:2 · KJV"].firstMatch
        XCTAssertTrue(second.waitForExistence(timeout: 5))
        XCTAssertTrue(second.isHittable)
        app.swipeDown()
        XCTAssertTrue(first.isHittable)
    }

    func testCaptureMobileDesignReference() {
        let app = XCUIApplication()
        app.launchArguments = ["-homeIntroductionComplete", "YES", "-introAccountPending", "NO", "-reader.live", "NO", "-readingVerse", "1", "-faithMode", "NO", "-darkAppearance", "NO", "-lastCheckIn", "0", "-checkInDays", "", "-lastDNSCheck", ""]
        app.launch()
        func capture(_ name: String) {
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "reference-" + name
            shot.lifetime = .keepAlways
            add(shot)
        }
        capture("home")
        app.buttons["Check in"].tap()
        XCTAssertTrue(app.buttons["Save check-in"].waitForExistence(timeout: 5))
        capture("check")
        app.buttons["Done"].tap()
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.buttons["View introduction"].waitForExistence(timeout: 5))
        capture("settings")
        app.buttons["Done"].tap()
        app.tabBars.buttons["Read"].tap()
        capture("read")
        app.buttons["Read chapter"].firstMatch.tap()
        capture("chapter")
        app.tabBars.buttons["Protection"].tap()
        capture("protection")
        openAccountabilityPartner(app)
        capture("partners")
        app.buttons["Preview weekly report"].tap()
        capture("preview")
        app.terminate()
        app.launchArguments = ["-homeIntroductionComplete", "YES", "-introAccountPending", "NO", "-reader.live", "NO", "-readingVerse", "1", "-darkAppearance", "YES", "-lastCheckIn", "0", "-checkInDays", ""]
        app.launch()
        capture("dark-home")
        app.tabBars.buttons["Read"].tap()
        capture("dark-read")
        app.terminate()
        app.launchArguments = ["-homeIntroductionComplete", "NO", "-introAccountPending", "NO", "-darkAppearance", "NO", "-faithMode", "NO"]
        app.launch()
        capture("intro1")
        app.buttons["Continue"].tap()
        capture("intro2")
        app.buttons["Continue"].tap()
        capture("intro3")
        app.terminate()
        app.launchArguments = ["-homeIntroductionComplete", "YES", "-introAccountPending", "YES", "-darkAppearance", "NO"]
        app.launch()
        XCTAssertTrue(app.buttons["Send code"].waitForExistence(timeout: 5))
        capture("email")
    }

    private func openAccountabilityPartner(_ app: XCUIApplication) {
        let link = app.buttons["Accountability partner"]
        for _ in 0..<4 {
            if link.exists && link.isHittable { break }
            app.swipeUp()
        }
        link.tap()
    }

    func testShieldControlInProtection() {
        let app = XCUIApplication()
        app.launchArguments = ["-homeIntroductionComplete", "YES", "-introAccountPending", "NO", "-lastDNSCheck", "Earlier connection check"]
        app.launch()
        enterHomeIfNeeded(app)
        app.tabBars.buttons["Protection"].tap()
        let overview = XCTAttachment(screenshot: app.screenshot())
        overview.name = "Protection overview"
        overview.lifetime = .keepAlways
        add(overview)
        XCTAssertFalse(app.staticTexts["savedDNSCheck"].exists)
        XCTAssertFalse(app.buttons["Enable Screen Time shield"].exists)
        XCTAssertFalse(app.buttons["Remove configuration"].exists)
        app.buttons["shieldSettings"].tap()
        XCTAssertTrue(app.buttons["Enable Screen Time shield"].exists || app.buttons["Choose apps and websites"].exists)
        app.buttons["Set a Screen Time passcode with a partner"].tap()
        let recovery = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Apple Account recovery")).firstMatch
        for _ in 0..<3 {
            if recovery.exists { break }
            app.swipeUp()
        }
        XCTAssertTrue(recovery.exists)
        app.navigationBars["App and website shield"].buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Protection"].waitForExistence(timeout: 3))
        #if targetEnvironment(simulator)
        app.buttons["Website filter settings"].tap()
        XCTAssertTrue(app.navigationBars["Website filter settings"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Coverage and troubleshooting"].exists)
        XCTAssertEqual(app.staticTexts["savedDNSCheck"].label, "Earlier connection check")
        #endif
    }

    func testFamiliesProfileExplainsReportingOnPhone() throws {
        guard ProcessInfo.processInfo.environment["LOGOS_TEST_FAMILIES_PROFILE"] == "1" else {
            throw XCTSkip("Requires an iPhone using the Families profile.")
        }
        let app = XCUIApplication()
        app.launch()
        enterHomeIfNeeded(app)
        app.tabBars.buttons["Protection"].tap()
        XCTAssertTrue(app.staticTexts["familiesFilterNotice"].waitForExistence(timeout: 6))
    }

    func testSelectedDNSBlocksHarmlessFixtureOnPhone() throws {
        guard ProcessInfo.processInfo.environment["LOGOS_TEST_SELECTED_DNS"] == "1" else {
            throw XCTSkip("Requires an iPhone with filtering selected.")
        }
        let app = XCUIApplication()
        app.launch()
        enterHomeIfNeeded(app)
        app.tabBars.buttons["Protection"].tap()
        let check = app.buttons.matching(NSPredicate(
            format: "label IN %@", ["Test website filter", "Test and save result"]
        )).firstMatch
        guard check.waitForExistence(timeout: 6) else {
            let detail = app.staticTexts["filterDetail"]
            XCTFail(detail.exists ? detail.label : "The Protection tab did not offer a filter check.")
            return
        }
        let monitor = NWPathMonitor()
        monitor.start(queue: DispatchQueue(label: "logos.tests.network-path"))
        defer { monitor.cancel() }
        let connected = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            monitor.currentPath.status == .satisfied
        }, object: nil)
        guard XCTWaiter.wait(for: [connected], timeout: 5) == .completed else {
            XCTFail("The iPhone has no active network path.")
            return
        }
        let path = monitor.currentPath
        let interfaces: [(String, NWInterface.InterfaceType)] = [
            ("wifi", .wifi), ("cellular", .cellular), ("ethernet", .wiredEthernet)
        ]
        let active = interfaces.filter { path.usesInterfaceType($0.1) }.map { $0.0 }
        let evidence = XCTAttachment(string: "Active interfaces: " + active.joined(separator: ", "))
        evidence.name = "Network path during the filter check"
        evidence.lifetime = .keepAlways
        add(evidence)
        if let expected = ProcessInfo.processInfo.environment["LOGOS_TEST_INTERFACE"], !active.contains(expected) {
            XCTFail("Expected \(expected), observed \(active)")
            return
        }
        let savesToAccount = check.label == "Test and save result"
        check.tap()
        let blocked = app.staticTexts["currentDNSCheck"].firstMatch
        XCTAssertTrue(blocked.waitForExistence(timeout: 20))
        XCTAssertTrue(blocked.label.contains("The filter blocked the harmless test site. The comparison site returned an address."))
        if savesToAccount { XCTAssertTrue(app.staticTexts["Check saved to your account."].waitForExistence(timeout: 12)) }
    }

    func testShareSafeCheckWithDashboard() throws {
        guard let pass = ProcessInfo.processInfo.environment["LOGOS_PAIRING_PASS"] else {
            throw XCTSkip("Set TEST_RUNNER_LOGOS_PAIRING_PASS to a one-use simulator pairing pass.")
        }
        let app = XCUIApplication()
        app.launch()
        enterHomeIfNeeded(app)
        app.tabBars.buttons["Protection"].tap()
        app.buttons["Website filter settings"].tap()
        guard app.buttons["Dashboard connection"].exists else { throw XCTSkip("Legacy pairing requires a guest session.") }
        app.buttons["Dashboard connection"].tap()
        let forget = app.buttons["Forget connection"]
        if forget.exists { throw XCTSkip("Run pairing on a simulator with no existing dashboard connection.") }
        let field = app.textFields["Pairing pass"]
        field.tap()
        field.typeText(pass)
        app.buttons["Connect device"].tap()
        let share = app.buttons["Run and share safe check"]
        XCTAssertTrue(share.waitForExistence(timeout: 15))
        share.tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH %@", "Sent to your dashboard.")).firstMatch.waitForExistence(timeout: 30))
        forget.tap()
    }

    func testReadWhileAPIIsUnavailable() throws {
        guard ProcessInfo.processInfo.environment["LOGOS_TEST_UNAVAILABLE_READER"] == "1" else {
            throw XCTSkip("Requires a simulator build pointing at an unreachable reading API.")
        }
        let app = XCUIApplication()
        app.launchArguments = ["-homeIntroductionComplete", "YES", "-introAccountPending", "NO", "-reader.live", "YES"]
        app.launch()
        app.tabBars.buttons["Read"].tap()
        XCTAssertTrue(app.staticTexts["A Psalm of David. The LORD is my shepherd; I shall not want."].waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["Retry"].waitForExistence(timeout: 22))
        app.buttons["Retry"].tap()
        app.buttons["Read Psalm 23 offline"].tap()
        XCTAssertTrue(app.navigationBars["Psalm 23"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["King James Version"].exists)
    }

    func testLiveChapterFromLocalAPI() throws {
        guard ProcessInfo.processInfo.environment["LOGOS_TEST_LIVE_READER"] == "1" else {
            throw XCTSkip("Requires a running, seeded reading API.")
        }
        let app = XCUIApplication()
        app.launchArguments = ["-homeIntroductionComplete", "YES", "-introAccountPending", "NO", "-reader.live", "YES"]
        app.launch()
        app.tabBars.buttons["Read"].tap()
        let permission = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons["Allow"]
        if permission.waitForExistence(timeout: 2) { permission.tap() }
        let chapterButtons = app.buttons.matching(identifier: "Read chapter")
        guard chapterButtons.firstMatch.waitForExistence(timeout: 24) else {
            XCTFail("Live chapter unavailable. " + app.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " "))
            return
        }
        let referenceQuery = app.staticTexts.matching(NSPredicate(format: "label ENDSWITH ' · KJV'"))
        let reference = try XCTUnwrap(referenceQuery.allElementsBoundByIndex.first { $0.isHittable }).label
        let chapter = try XCTUnwrap(reference.split(separator: ":").first).description
        try XCTUnwrap(chapterButtons.allElementsBoundByIndex.first { $0.isHittable }).tap()
        XCTAssertTrue(app.navigationBars[chapter].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Authorized King James Version"].waitForExistence(timeout: 12))
        app.navigationBars.buttons.firstMatch.tap()
        app.terminate()
        app.launch()
        app.buttons.containing(NSPredicate(format: "label CONTAINS 'Continue reading'")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts[reference].waitForExistence(timeout: 12))
        XCTAssertTrue(app.staticTexts[reference].isHittable)
    }

    func testOpenMeasuredPartnerWeek() throws {
        #if targetEnvironment(simulator)
        let environment = ProcessInfo.processInfo.environment
        guard let email = environment["LOGOS_TEST_WEEK_PARTNER"], email.hasSuffix("@example.test"),
              let owner = environment["LOGOS_TEST_WEEK_OWNER"], let expected = environment["LOGOS_TEST_WEEK_COUNT"] else {
            throw XCTSkip("Requires a local Mailpit partner account with a measured fixture week.")
        }
        let app = XCUIApplication()
        app.launchArguments = ["-homeIntroductionComplete", "YES", "-reader.live", "YES"]
        app.launch()
        enterHomeIfNeeded(app)
        app.tabBars.buttons["Protection"].tap()
        openAccountabilityPartner(app)
        let signIn = app.buttons["Sign in to manage partners"]
        if signIn.waitForExistence(timeout: 2) {
            signIn.tap()
            app.textFields["Email"].tap()
            app.textFields["Email"].typeText(email)
            app.buttons["Send code"].coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).tap()
            let code = app.textFields["Email code"]
            XCTAssertTrue(code.waitForExistence(timeout: 8))
            code.tap()
            code.typeText(try readLocalEmailCode(sentTo: email))
            app.buttons["Verify code"].coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        }
        XCTAssertTrue(app.staticTexts[owner].waitForExistence(timeout: 12))
        app.buttons["View weekly report"].firstMatch.tap()
        let count = app.descendants(matching: .any).matching(identifier: "weeklyRequestCount").firstMatch
        XCTAssertTrue(count.waitForExistence(timeout: 8))
        XCTAssertEqual(count.value as? String, expected)
        app.tabBars.buttons["Read"].tap()
        app.buttons["Reader options"].tap()
        app.buttons[email].tap()
        app.buttons["Sign out"].tap()
        #else
        throw XCTSkip("Local Mailpit fixture runs on the simulator.")
        #endif
    }

    func testPersonalizedReaderWithTestAccount() throws {
        let environment = ProcessInfo.processInfo.environment
        let useInbox = environment["LOGOS_TEST_MAILPIT"] == "1"
        let address = environment["LOGOS_TEST_READER_EMAIL"] ?? (useInbox ? "ui-\(UUID().uuidString.lowercased())@example.test" : nil)
        guard let email = address, useInbox || environment["LOGOS_TEST_READER_OTP"] != nil else {
            throw XCTSkip("Requires a dedicated reader test account.")
        }
        let app = XCUIApplication()
        #if targetEnvironment(simulator)
        app.launchArguments = ["-reader.live", "YES", "-homeIntroductionComplete", useInbox ? "NO" : "YES"]
        #else
        app.launchArguments = ["-reader.live", "YES"]
        #endif
        app.launch()
        if useInbox && app.staticTexts["Meet Logos."].exists {
            app.buttons["Continue"].tap()
            app.buttons["Continue"].tap()
            app.buttons["Finish introduction"].tap()
        }
        let fromIntroduction = app.textFields["Email"].waitForExistence(timeout: 3)
        if !fromIntroduction {
            #if targetEnvironment(simulator)
            if !app.tabBars.buttons["Read"].exists {
                app.terminate()
                app.launchArguments = ["-reader.live", "YES", "-homeIntroductionComplete", "YES"]
                app.launch()
            }
            #endif
            app.tabBars.buttons["Read"].tap()
            app.buttons["Reader options"].tap()
            #if targetEnvironment(simulator)
            if useInbox && !app.buttons["Sign in to Logos"].exists {
                // A previously interrupted run may still have its synthetic account signed in.
                let fixture = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'ui-' AND label ENDSWITH '@example.test'")).firstMatch
                if fixture.exists {
                    fixture.tap()
                    app.buttons["Sign out"].tap()
                    app.buttons["Reader options"].tap()
                }
            }
            #endif
            guard app.buttons["Sign in to Logos"].exists else { throw XCTSkip("A reader is already signed in.") }
            app.buttons["Sign in to Logos"].tap()
        }
        XCTAssertFalse(app.textFields["Email code"].exists)
        app.textFields["Email"].tap()
        app.textFields["Email"].typeText(email)
        app.buttons["Send code"].coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).tap()
        let input = app.textFields["Email code"]
        XCTAssertTrue(input.waitForExistence(timeout: 8))
        XCTAssertFalse(app.textFields["Email"].exists)
        if useInbox {
            app.buttons["Verify code"].tap()
            XCTAssertTrue(app.staticTexts["Enter the 6-digit code from the email."].waitForExistence(timeout: 3))
        }
        input.tap()
        let code = try useInbox ? readLocalEmailCode(sentTo: email) : XCTUnwrap(environment["LOGOS_TEST_READER_OTP"])
        input.typeText(code)
        app.buttons["Verify code"].coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        if fromIntroduction {
            XCTAssertTrue(app.tabBars.buttons["Read"].waitForExistence(timeout: 8))
            app.tabBars.buttons["Read"].tap()
            app.launchArguments = ["-reader.live", "YES", "-homeIntroductionComplete", "YES"]
        }
        let options = app.buttons["Reader options"]
        XCTAssertTrue(app.navigationBars["Reading topics"].waitForExistence(timeout: 16))
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let later = app.buttons["Not Now"]
        if later.waitForExistence(timeout: 3) { later.tap() }
        else if springboard.buttons["Not Now"].exists { springboard.buttons["Not Now"].tap() }
        let topic = app.buttons["Comfort"].firstMatch
        XCTAssertTrue(topic.waitForExistence(timeout: 8))
        topic.tap()
        app.navigationBars["Reading topics"].buttons["Save"].tap()
        XCTAssertTrue(app.navigationBars["Reading topics"].waitForNonExistence(timeout: 12))
        let save = app.buttons.matching(identifier: "Save").allElementsBoundByIndex.first { $0.isHittable }
        try XCTUnwrap(save).tap()
        options.tap()
        app.buttons["Saved verses"].tap()
        XCTAssertTrue(app.navigationBars["Saved verses"].exists)
        let saved = app.collectionViews.buttons.firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 8))
        saved.tap()
        XCTAssertTrue(app.staticTexts["Authorized King James Version"].waitForExistence(timeout: 8))
        app.terminate()
        app.launch()
        if useInbox {
            app.tabBars.buttons["Protection"].tap()
            openAccountabilityPartner(app)
            app.buttons["Add partner"].tap()
            let partner = "partner-" + UUID().uuidString.prefix(8).lowercased() + "@example.test"
            let field = app.textFields["Partner email or pilot username"]
            field.tap()
            field.typeText(partner + "\n")
            let approval = app.switches["partnerConsent"]
            if !approval.isHittable { app.swipeUp() }
            approval.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
            XCTAssertEqual(approval.value as? String, "1")
            let create = app.buttons["Create invitation"]
            if !create.isHittable { app.swipeUp() }
            XCTAssertTrue(create.isEnabled)
            create.tap()
            XCTAssertTrue(app.staticTexts[partner].waitForExistence(timeout: 8))
            app.buttons["Cancel invitation"].tap()
            XCTAssertTrue(app.staticTexts["Your report · Revoked"].waitForExistence(timeout: 8))
        }
        app.tabBars.buttons["Read"].tap()
        options.tap()
        app.buttons[email].tap()
        app.buttons["Sign out"].tap()
        XCTAssertTrue(options.waitForExistence(timeout: 8))
    }

    func testDeleteSyntheticAccount() throws {
        #if targetEnvironment(simulator)
        guard ProcessInfo.processInfo.environment["LOGOS_TEST_MAILPIT"] == "1" else {
            throw XCTSkip("Requires the isolated local API and Mailpit.")
        }
        let email = "delete-" + UUID().uuidString.lowercased() + "@example.test"
        let app = XCUIApplication()
        app.launchArguments = ["-homeIntroductionComplete", "YES", "-introAccountPending", "NO"]
        app.launch()
        app.buttons["Settings"].tap()
        let signIn = app.buttons["Sign in to Logos"]
        try XCTSkipUnless(signIn.waitForExistence(timeout: 4), "Requires a signed-out simulator.")
        signIn.tap()
        app.textFields["Email"].tap()
        app.textFields["Email"].typeText(email)
        app.buttons["Send code"].tap()
        let code = app.textFields["Email code"]
        XCTAssertTrue(code.waitForExistence(timeout: 8))
        code.tap()
        code.typeText(try readLocalEmailCode(sentTo: email))
        app.buttons["Verify code"].tap()
        let account = app.buttons[email]
        XCTAssertTrue(account.waitForExistence(timeout: 8))
        account.tap()
        app.buttons["Delete account"].tap()
        app.buttons["Permanently delete account"].tap()
        XCTAssertTrue(signIn.waitForExistence(timeout: 12))
        app.terminate()
        app.launch()
        app.buttons["Settings"].tap()
        XCTAssertTrue(signIn.waitForExistence(timeout: 5))
        #else
        throw XCTSkip("Uses a synthetic simulator account.")
        #endif
    }

    private func readLocalEmailCode(sentTo email: String) throws -> String {
        #if targetEnvironment(simulator)
        struct Message: Decodable { let ID: String }
        struct Search: Decodable { let messages: [Message] }
        struct Body: Decodable { let Text: String }
        let inbox = URL(string: "http://127.0.0.1:54324/api/v1")!
        let search = inbox.appending(path: "search").appending(queryItems: [URLQueryItem(name: "query", value: "to:" + email)])
        for _ in 0..<20 {
            let result = try JSONDecoder().decode(Search.self, from: Data(contentsOf: search))
            if let message = result.messages.first {
                let body = try JSONDecoder().decode(Body.self, from: Data(contentsOf: inbox.appending(path: "message/" + message.ID)))
                if let digits = body.Text.range(of: #"(?m)^\s*([0-9]{6})\s*$"#, options: .regularExpression) {
                    return body.Text[digits].trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
            Thread.sleep(forTimeInterval: 0.25)
        }
        #else
        // Mailpit stays on the Mac. The device test receives only its own synthetic code via USB.
        guard email.hasPrefix("ui-"), email.hasSuffix("@example.test"), !email.contains("/") else {
            throw XCTSkip("Physical device tests require a dedicated local test address.")
        }
        let file = FileManager.default.temporaryDirectory.appending(path: email + ".otp")
        for _ in 0..<120 {
            if let code = try? String(contentsOf: file, encoding: .utf8), code.range(of: #"^[0-9]{6}$"#, options: .regularExpression) != nil {
                try FileManager.default.removeItem(at: file)
                return code
            }
            Thread.sleep(forTimeInterval: 0.25)
        }
        #endif
        throw NSError(domain: "LogosTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "No code arrived in the local test inbox."])
    }

    private func enterHomeIfNeeded(_ app: XCUIApplication) {
        if app.staticTexts["Meet Logos."].waitForExistence(timeout: 1) {
            app.buttons["Continue"].tap()
            app.buttons["Continue"].tap()
            app.buttons["Finish introduction"].tap()
        }
        if app.buttons["Continue as guest"].waitForExistence(timeout: 1) { app.buttons["Continue as guest"].tap() }
    }

    func testReadingAndProtectionEntryPoints() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-reader.live", "NO"]
        app.launch()
        enterHomeIfNeeded(app)
        app.tabBars.buttons["Read"].tap()
        XCTAssertTrue(app.navigationBars["Read"].waitForExistence(timeout: 4))
        func currentReference() throws -> String {
            let references = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Psalm 23:'"))
            return try XCTUnwrap(references.allElementsBoundByIndex.first { $0.isHittable }).label
        }
        let firstReference = try currentReference()
        let reader = app.scrollViews.firstMatch
        if firstReference.hasPrefix("Psalm 23:6") { reader.swipeDown() } else { reader.swipeUp() }
        let reference = try currentReference()
        XCTAssertNotEqual(reference, firstReference)
        let chapters = app.buttons.matching(identifier: "Read chapter")
        try XCTUnwrap(chapters.allElementsBoundByIndex.first { $0.isHittable }).tap()
        XCTAssertTrue(app.navigationBars["Psalm 23"].waitForExistence(timeout: 3))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.staticTexts[reference].isHittable)
        app.terminate()
        app.launch()
        app.buttons.containing(NSPredicate(format: "label CONTAINS 'Continue reading'")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts[reference].isHittable)
        app.tabBars.buttons["Protection"].tap()
        XCTAssertTrue(app.navigationBars["Protection"].waitForExistence(timeout: 3))
        openAccountabilityPartner(app)
        app.buttons["Preview weekly report"].tap()
        XCTAssertTrue(app.navigationBars["Report preview"].exists)
    }

    func testAccountFollowsIntroduction() {
        let app = XCUIApplication()
        app.launchArguments = ["-homeIntroductionComplete", "NO"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Meet Logos."].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Send code"].exists)
        app.buttons["Continue"].tap()
        app.buttons["Christian encouragement"].tap()
        app.buttons["Back"].tap()
        app.buttons["Continue"].tap()
        XCTAssertTrue(app.buttons["Christian encouragement"].isSelected)
        app.buttons["Continue"].tap()
        XCTAssertTrue(app.staticTexts["Your privacy."].exists)
        XCTAssertFalse(app.buttons["Send code"].exists)
        app.buttons["Finish introduction"].tap()
        XCTAssertTrue(app.staticTexts["Continue with email"].waitForExistence(timeout: 5))
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Sign up after introduction"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        XCTAssertFalse(app.buttons["Send code"].isEnabled)
        XCTAssertFalse(app.textFields["Email code"].exists)
        app.terminate()
        app.launchArguments = []
        app.launch()
        XCTAssertTrue(app.staticTexts["Continue with email"].waitForExistence(timeout: 5))
        app.buttons["Continue as guest"].tap()
        XCTAssertTrue(app.navigationBars["Home"].waitForExistence(timeout: 5))
    }

    func testPrivateCheckIn() {
        let app = XCUIApplication()
        app.launch()
        enterHomeIfNeeded(app)
        app.buttons["Check in"].tap()
        app.buttons["Christian"].tap()
        XCTAssertTrue(app.staticTexts["A moment for prayer"].exists)
        app.buttons["Neutral"].tap()
        app.buttons.containing(NSPredicate(format: "label CONTAINS 'How are you feeling?'")).firstMatch.tap()
        app.buttons["Ready to refocus"].firstMatch.tap()
        app.buttons["Save check-in"].tap()
        XCTAssertTrue(app.navigationBars["Home"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label ENDSWITH 'of the last 7 days' AND NOT label BEGINSWITH '0 '")).firstMatch.exists)
        app.terminate()
        app.launch()
        app.buttons["Check in"].tap()
        XCTAssertTrue(app.staticTexts["Ready to refocus"].exists)
        app.buttons["Delete check-in"].tap()
        XCTAssertFalse(app.buttons["Delete check-in"].exists)
    }

    func testBrowseBibleAndSearchReference() throws {
        guard ProcessInfo.processInfo.environment["LOGOS_TEST_LIVE_READER"] == "1" else {
            throw XCTSkip("Requires a running, seeded reading API.")
        }
        let app = XCUIApplication()
        app.launchArguments = ["-homeIntroductionComplete", "YES", "-introAccountPending", "NO", "-reader.live", "YES"]
        app.launch()
        app.tabBars.buttons["Read"].tap()
        let permission = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons["Allow"]
        if permission.waitForExistence(timeout: 2) { permission.tap() }
        let bible = app.navigationBars.buttons["Bible"]
        XCTAssertTrue(bible.waitForExistence(timeout: 8))
        bible.tap()
        let genesis = app.buttons["Genesis"]
        XCTAssertTrue(genesis.waitForExistence(timeout: 12))
        genesis.tap()
        app.buttons["Chapter 1"].tap()
        XCTAssertTrue(app.navigationBars["Genesis 1"].waitForExistence(timeout: 12))
        let firstVerse = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Verse 1. In the beginning'")).firstMatch
        XCTAssertTrue(firstVerse.waitForExistence(timeout: 12))
        app.buttons["Next chapter, Genesis 2"].tap()
        XCTAssertTrue(app.navigationBars["Genesis 2"].waitForExistence(timeout: 12))
        app.navigationBars.buttons.firstMatch.tap()
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Bible"].waitForExistence(timeout: 4))
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 4))
        search.tap()
        search.typeText("1 Cor 13:4-7\n")
        XCTAssertTrue(app.navigationBars["1 Corinthians 13"].waitForExistence(timeout: 12))
        let anchor = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Verse 4. Charity suffereth long'")).firstMatch
        XCTAssertTrue(anchor.waitForExistence(timeout: 12))
        XCTAssertTrue(anchor.isHittable)
    }
}
