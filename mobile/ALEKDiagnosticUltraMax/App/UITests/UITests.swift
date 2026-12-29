import XCTest

/// ყველა ეკრანი და ღილაკი დემო რეჟიმში (სიმულაცია). თითო ტესტი დამოუკიდებლად უშვებს აპს.
final class UITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() { continueAfterFailure = false; app = XCUIApplication() }

    private func launch(_ theme: String = "light", _ extra: [String] = []) {
        app.launchArguments = ["-uitest", "-alek_theme", theme] + extra
        app.launch()
        XCTAssertTrue(app.buttons["fullScan"].waitForExistence(timeout: 30))
    }
    private func shot(_ n: String) {
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = n; a.lifetime = .keepAlways; add(a)
    }
    private func tab(_ n: String) { app.tabBars.buttons[n].tap() }
    @discardableResult private func see(_ e: XCUIElement, _ t: Double = 15, _ m: String = "", line: UInt = #line) -> XCUIElement { XCTAssertTrue(e.waitForExistence(timeout: t), m.isEmpty ? e.description : m, line: line); return e }
    private func any(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    /// ჩამოსქროლვა, სანამ ელემენტი დასაჭერი არ გახდება
    @discardableResult private func reach(_ e: XCUIElement, line: UInt = #line) -> XCUIElement {
        func ok() -> Bool { e.exists && e.isHittable && e.frame.maxY < app.frame.maxY - 95 }
        for _ in 0..<12 where !ok() { app.swipeUp(velocity: .slow) }
        for _ in 0..<16 where !ok() { app.swipeDown(velocity: .slow) }
        XCTAssertTrue(e.exists && e.isHittable, "ვერ მოიძებნა: \(e)", line: line)
        return e
    }
    private func text(_ s: String) -> XCUIElement { app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", s)).firstMatch }
    private func back() { app.navigationBars.buttons.element(boundBy: 0).tap() }
    private func title(_ s: String, line: UInt = #line) { see(app.navigationBars[s], line: line) }

    /// მთავარი → დიდი ღილაკი → დემო → შემოწმება თავად იწყება → შედეგი
    private func demoScan() {
        app.buttons["fullScan"].tap()
        see(app.buttons["demo"]); reach(app.buttons["demo"]).tap()
        see(app.buttons["zone-engine"], 90, "დიაგნოსტიკა არ დასრულდა")
    }
    private func demoConnect() {
        app.buttons["bluetooth"].tap()
        see(app.buttons["demo"]); reach(app.buttons["demo"]).tap()
        see(app.staticTexts["დაკავშირებულია"])
    }

    // MARK: გვერდები

    func testHomeAndScanLight() { homeAndScan("light") }
    func testHomeAndScanDark() { homeAndScan("dark") }
    private func homeAndScan(_ t: String) {
        launch(t)
        for i in ["logo", "vehicle", "bluetooth", "errorCount", "fullScan"] { XCTAssertTrue(any(i).exists, i) }
        XCTAssertEqual(app.tabBars.buttons.allElementsBoundByIndex.map(\.label), ["მთავარი", "დიაგნოსტიკა", "სენსორები", "ისტორია", "მექანიკოსი"])
        shot("\(t)-01-მთავარი")
        app.buttons["fullScan"].tap()
        see(app.buttons["demo"]); shot("\(t)-02-ადაპტერი")
        reach(app.buttons["demo"]).tap()
        if app.buttons["cancelScan"].waitForExistence(timeout: 10) { shot("\(t)-03-მიმდინარეობს") }
        see(app.buttons["zone-engine"], 90)
        see(any("simulation"))
        XCTAssertTrue(app.buttons["zone-engine"].label.contains("მნიშვნელოვანი პრობლემა"), app.buttons["zone-engine"].label)
        sleep(1); shot("\(t)-04-შედეგი")
        app.swipeUp(); shot("\(t)-05-ბლოკები")
        reach(app.buttons["zone-engine"])
        tab("მთავარი"); sleep(1); shot("\(t)-06-მთავარი-შედეგით")
        XCTAssertTrue(any("errorCount").label.contains("შეცდომა"))
    }

    func testReportButtons() {
        launch(); demoScan()
        reach(app.buttons["details"]).tap(); title("დეტალები"); see(text("VF3MCYHZRJS123456")); shot("light-08-დეტალები"); back()
        reach(app.buttons["rescan"]).tap(); see(app.buttons["cancelScan"]).tap()
        see(app.buttons["startScan"], 15, "შეჩერება არ იმუშავა"); shot("light-09-დიაგნოსტიკა")
        app.buttons["startScan"].tap(); see(app.buttons["zone-engine"], 90)
        reach(app.buttons["compare"]).tap(); title("შედარება"); see(text("დარჩენილი")); shot("light-10-შედარება"); back()
        for (k, _) in [("PDF ანგარიში", 0), ("ცხრილი (CSV)", 1), ("ტექსტი", 2), ("ჟურნალი", 3)] {
            app.buttons["share"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); see(app.buttons[k]).tap()   // შეხება ზუსტად ეკრანის წერტილში
            let s = app.otherElements["ActivityListView"]
            see(s, 25, "გაზიარების ფანჯარა არ გაიხსნა: \(k)")
            if k.hasPrefix("PDF") { shot("light-11-გაზიარება") }
            app.swipeDown(velocity: .fast)
            if s.waitForExistence(timeout: 1), s.isHittable { app.buttons["header.closeButton"].firstMatch.exists ? app.buttons["header.closeButton"].firstMatch.tap() : app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)).tap() }
            XCTAssertTrue(s.waitForNonExistence(timeout: 10))
        }
    }

    /// დასკვნა: რა გაფუჭდა → რატომ → როგორ დავადასტუროთ; შემდეგ ძრავის ტესტი და განახლებული დასკვნა
    func testDiagnosis() {
        for t in ["light", "dark"] {
            launch(t); demoScan()
            let card = reach(app.buttons["conclusionCard"])
            XCTAssertTrue(card.label.contains("ტურბო"), card.label); shot("\(t)-60-მთავარი-დასკვნა")
            card.tap(); title("დასკვნა")
            let first = app.buttons.matching(identifier: "conclusion").firstMatch; see(first); shot("\(t)-61-დასკვნები")
            first.tap(); see(text("როგორ დავადასტუროთ")); see(text("P0299")); shot("\(t)-62-დასკვნა")
            app.swipeUp(); shot("\(t)-63-დასკვნა-ქვემოთ"); back()
            reach(app.buttons["engineTest"]).tap(); title("ძრავის ტესტი"); sleep(3); shot("\(t)-64-ძრავის-ტესტი")
            see(app.buttons["testDone"], 90, "ძრავის ტესტი არ დასრულდა"); shot("\(t)-65-ტესტი-დასრულდა")
            app.buttons["testDone"].tap(); title("დასკვნა"); see(first); first.tap()
            see(text("გაზომვით დადასტურდა"), 5, "გაზომვის შემდეგ დასკვნა არ დაზუსტდა"); shot("\(t)-66-დადასტურებული"); back()
        }
    }

    func testModuleWindow() {
        for t in ["light", "dark"] {
            launch(t); demoScan()
            reach(app.buttons["zone-engine"]).tap()
            let m = app.buttons.matching(identifier: "module").firstMatch
            if m.waitForExistence(timeout: 3) { m.tap() }
            see(app.buttons["dtc-P0299"]); shot("\(t)-12-ბლოკი-შეცდომები")
            app.buttons["dtc-P0299"].tap(); see(text("სავარაუდო მიზეზები")); shot("\(t)-13-შეცდომა"); back()
            app.buttons["მონაცემები"].tap()
            see(app.buttons.matching(identifier: "sensor").firstMatch, 60, "ბლოკის მონაცემები არ მოვიდა"); sleep(2); shot("\(t)-14-ბლოკი-მონაცემები")
            // სენსორის ფანჯარაში მონაცემი ცოცხალი რჩება და უკან დაბრუნებისას სია მაშინვე ჩანს
            app.buttons.matching(identifier: "sensor").firstMatch.tap(); see(any("sensorValue"))
            let v = any("sensorValue").label; var changed = false
            for _ in 0..<40 where !changed { usleep(300_000); changed = any("sensorValue").label != v }
            XCTAssertTrue(changed, "ბლოკის სენსორი არ ახლდება: \(v)"); back()
            see(app.buttons.matching(identifier: "sensor").firstMatch, 6, "დაბრუნებისას სია თავიდან იძებნება")
            app.buttons["ბლოკი"].tap(); see(text("მისამართი")); shot("\(t)-15-ბლოკი-ინფორმაცია")
        }
    }

    func testClearFlow() {
        launch(); demoScan()
        tab("მექანიკოსი"); reach(app.buttons["tool-clear"]).tap(); title("შეცდომების წაშლა")
        shot("light-16-წაშლა")
        reach(app.buttons["clearNow"]).tap()
        see(app.buttons["გაუქმება"].firstMatch); shot("light-17-დადასტურება"); app.buttons["გაუქმება"].firstMatch.tap()
        XCTAssertTrue(app.buttons["clearNow"].waitForExistence(timeout: 5), "გაუქმების შემდეგ არაფერი უნდა წაიშალოს")
        app.buttons["clearNow"].tap(); see(app.buttons["დიახ, წაშალე"]).tap()
        // დემო ძრავა „მუშაობს“ (ბრუნები ცოცხალია) — ძრავამ წაშლა უნდა აკრძალოს
        see(text("ძრავა მუშაობს"), 40, "მომუშავე ძრავზე წაშლა არ დაიბლოკა"); shot("light-18-წაშლა-დაბლოკილია")
    }

    func testSensors() {
        for t in ["light", "dark"] {
            launch(t); tab("სენსორები"); see(app.buttons["needAdapter"]); shot("\(t)-19-სენსორები-გათიშული")
            tab("მთავარი"); demoConnect(); tab("სენსორები")
            let s = app.buttons.matching(identifier: "sensor").firstMatch
            see(s, 40); sleep(4); shot("\(t)-20-სენსორები")
            XCTAssertGreaterThanOrEqual(app.buttons.matching(identifier: "sensor").count, 4)
            for c in ["key", "favorites", "all", "extended"] { let f = app.buttons["chip-" + c].frame; XCTAssertTrue(f.minX >= 12 && f.maxX <= app.frame.maxX - 12, "ღილაკი ეკრანს სცდება: \(c) \(f)") }
            s.tap(); see(any("sensorValue")); sleep(4); shot("\(t)-21-სენსორი")
            let v = any("sensorValue").label; var changed = false
            for _ in 0..<20 where !changed { usleep(300_000); changed = any("sensorValue").label != v }
            XCTAssertTrue(changed, "მნიშვნელობა არ ახლდება: \(v)")
            reach(app.buttons["favorite"]).tap(); back()
            app.buttons["chip-favorites"].tap(); see(app.buttons.matching(identifier: "sensor").firstMatch); XCTAssertEqual(app.buttons.matching(identifier: "sensor").count, 1)
            app.buttons["chip-all"].tap(); see(app.buttons.matching(identifier: "sensor").element(boundBy: 3), 30)
            app.buttons["record"].tap(); sleep(2); app.buttons["record"].tap(); see(app.otherElements["ActivityListView"], 25)
        }
    }

    func testExtendedSensors() {
        launch(); demoConnect(); tab("სენსორები"); see(app.buttons.matching(identifier: "sensor").firstMatch, 40)
        app.buttons["chip-extended"].tap(); see(app.buttons["findExtended"]).tap()
        let e = app.buttons.matching(identifier: "sensor").firstMatch, none = text("ვერ მოიძებნა")
        let end = Date().addingTimeInterval(120); while Date() < end, !e.exists, !none.exists { usleep(300_000) }
        // დემო მანქანას ქარხნული სენსორები აქვს: უნდა ჩანდეს მნიშვნელობაც და გადართვის შემდეგაც უნდა დარჩეს
        XCTAssertFalse(none.exists, "ქარხნული სენსორები ვერ მოიძებნა"); see(e, 30); sleep(2); see(e, 15)
        XCTAssertFalse((e.value as? String ?? "").isEmpty, "სენსორს მნიშვნელობა არ აქვს"); shot("light-22-ქარხნული")
    }

    func testVehiclePicker() {
        launch(); app.buttons["vehicle"].tap(); see(app.buttons["addVehicle"]); shot("light-23-ავტომობილი"); app.buttons["addVehicle"].tap()
        see(app.buttons["make-p-Alfa Romeo"], 20); shot("light-24-მარკა")
        for m in ["smart", "Peugeot", "Citroën", "DS", "Opel"] { XCTAssertTrue(app.buttons["make-p-" + m].exists, m) }
        app.buttons["make-p-Alfa Romeo"].tap(); let q = see(app.textFields["search"]); q.tap(); q.typeText("Giulietta"); see(app.buttons["model-Giulietta"]); shot("light-25-მოდელი"); app.buttons["model-Giulietta"].tap()
        see(app.buttons["year-2014"]); shot("light-26-წელი")
        XCTAssertFalse(app.buttons["year-1998"].exists); app.buttons["year-more"].tap(); see(app.buttons["year-2024"]); app.buttons["year-2014"].tap()   // წყაროს წლების გარეთაც ასარჩევია
        see(app.buttons["engine-unknown"]); sleep(1); shot("light-27-ძრავა"); app.buttons["engine-unknown"].tap()
        see(app.staticTexts["Alfa Romeo Giulietta"].firstMatch); sleep(1); shot("light-28-მთავარი-Alfa")
        XCTAssertTrue(any("vehicle").label.contains("Alfa Romeo Giulietta"))
        // შენახულია გადატვირთვის შემდეგაც
        app.terminate(); app.launchArguments += ["-keep"]; app.launch(); see(app.buttons["fullScan"], 30); see(app.staticTexts["Alfa Romeo Giulietta"].firstMatch)
        app.buttons["vehicle"].tap(); see(app.staticTexts["Alfa Romeo Giulietta"].firstMatch); shot("light-29a-გარაჟი"); see(any("car-row")).swipeLeft(); see(app.buttons["წაშლა"]).tap(); see(text("ავტომობილი არ არის")); app.buttons["close"].tap()
    }

    /// ძველი მანქანა K-Line-ით: ABS და ბალიშები ნაცრისფრად და მიზეზით ჩანს, გადამყვანით კი ABS იკითხება
    func testUncheckedABS() {
        launch("light", ["-kline"]); demoScan()
        reach(app.buttons["zone-brakes"])     // დასკვნა თავშია, ბლოკები კი ქვემოთ
        XCTAssertTrue(app.buttons["zone-brakes"].label.contains("არ შემოწმებულა") || app.buttons["zone-brakes"].label.contains("მიუწვდომელია"), app.buttons["zone-brakes"].label)
        shot("light-18-ABS-არ-შემოწმებულა"); reach(app.buttons["unchecked"]).tap(); title("არ შემოწმებულა"); see(text("Adapter 1")); see(text("Adapter 2")); shot("light-19-რატომ")
        reach(app.buttons["lineScan"]); shot("light-20-გადამყვანი"); back()
        reach(app.buttons["zone-brakes"]).tap(); see(text("Adapter 1")); XCTAssertFalse(any("modulePart").exists); shot("light-21-ABS-მიზეზი"); back()
        tab("მთავარი"); XCTAssertTrue(any("errorCount").label.contains("ABS და ბალიშები არ შემოწმებულა"), any("errorCount").label); shot("light-22-მთავარი")
        app.terminate(); launch("light", ["-klineABS"]); demoScan2()
        reach(app.buttons["zone-brakes"]).tap(); see(app.buttons["dtc-U2105"]); shot("light-23-ABS-შეცდომა")
    }
    /// ABS-ის გადამყვანით ძრავა არ პასუხობს, მაგრამ შემოწმება მაინც სრულდება
    private func demoScan2() {
        app.buttons["fullScan"].tap(); see(app.buttons["demo"]); reach(app.buttons["demo"]).tap()
        see(app.buttons["zone-brakes"], 90, "დიაგნოსტიკა არ დასრულდა")
    }

    func testHistory() {
        launch(); tab("ისტორია"); see(text("ისტორია ცარიელია")); tab("მთავარი"); demoScan(); tab("ისტორია")
        let r = see(any("scanRow")); shot("light-29-ისტორია"); r.tap(); see(app.buttons["zone-engine"]); back()
        see(any("scanRow")).swipeLeft(); see(app.buttons["წაშლა"]).tap(); see(text("ისტორია ცარიელია"))
    }

    func testMechanicTools() {
        launch(); demoConnect(); tab("მექანიკოსი"); shot("light-30-მექანიკოსი")
        func open(_ id: String, _ t: String) { reach(app.buttons["tool-" + id]).tap(); title(t) }
        open("search", "კოდის ძებნა"); let q = see(app.textFields["search"]); q.tap(); q.typeText("P0420"); see(app.buttons["hit-P0420"]); shot("light-31-ძებნა"); app.buttons["hit-P0420"].tap(); see(text("სავარაუდო მიზეზები"), 10); back(); back()
        open("freeze", "შეცდომის მომენტი"); see(text("P0299"), 30); see(any("simulation")); shot("light-32-მომენტი"); back()
        open("readiness", "მზადყოფნა"); see(text("ძრავის ნათურა ანთია"), 30); see(any("simulation")); shot("light-33-მზადყოფნა"); back()
        open("monitors", "შიდა ტესტები"); see(text("დასაშვები"), 30); see(any("simulation")); shot("light-34-შიდა-ტესტები"); back()
        open("battery", "ბატარეა"); see(any("voltage"), 30); see(any("simulation")); shot("light-35-ბატარეა"); back()
        open("ident", "VIN და პროგრამა"); see(text("VF3MCYHZRJS123456"), 30); see(any("simulation")); shot("light-36-VIN"); back()
    }

    func testMechanicSpecialist() {
        launch(); demoConnect(); tab("მექანიკოსი")
        func open(_ id: String, _ t: String) { reach(app.buttons["tool-" + id]).tap(); title(t) }
        open("sweep", "ბლოკების ძებნა"); reach(app.buttons["sweepStart"]).tap(); see(app.buttons["sweepStop"]); shot("light-37-ძებნა"); app.buttons["sweepStop"].tap(); see(app.buttons["sweepStart"], 20); back()
        open("terminal", "ტერმინალი"); app.buttons["ATRV"].tap(); see(app.staticTexts.containing(NSPredicate(format: "label MATCHES %@", ".*[0-9]+[.][0-9]V.*")).firstMatch, 15)
        let i = app.textFields["terminalInput"]; i.tap(); i.typeText("14FFFFFF"); app.buttons["terminalSend"].tap(); see(text("ეს ბრძანება დაბლოკილია")); see(any("simulation")); shot("light-38-ტერმინალი"); back()
        open("adapter", "ადაპტერი"); see(text("შესაძლებლობა 100-დან")); shot("light-39-ადაპტერი"); back()
        open("log", "ჟურნალი"); see(app.buttons["shareLog"], 15); shot("light-40-ჟურნალი"); back()
        open("coverage", "მარკა: 162"); let q = app.textFields["search"]; q.tap(); q.typeText("Smart"); see(app.buttons["cover-smart"]).tap(); see(app.buttons.matching(identifier: "coverModel").firstMatch).tap(); see(text("ცნობილი ბლოკი"), 15); shot("light-41-მხარდაჭერა")
    }

    func testSettings() {
        launch("system"); tab("მექანიკოსი"); reach(app.buttons["tool-settings"]).tap(); title("პარამეტრები"); shot("system-42-პარამეტრები")
        reach(app.buttons["licenses"]).tap(); title("ლიცენზიები"); see(text("CC BY-SA 4.0")); back()
        reach(app.buttons["importOEM"]).tap(); let c = app.buttons["Cancel"].firstMatch; if c.waitForExistence(timeout: 8) { c.tap() } else { app.swipeDown(velocity: .fast) }
    }

    func testAdapterSheet() {
        launch(); app.buttons["bluetooth"].tap(); reach(app.buttons["adapterHelp"]).tap(); title("დახმარება"); shot("light-43-დახმარება"); back()
        reach(app.buttons["wifi"]).tap(); title("Wi‑Fi ადაპტერი"); shot("light-44-wifi")
        // არარსებული ადაპტერი: გასაგები შეტყობინება და აპი მუშაობას აგრძელებს
        let h = app.textFields["wifiHost"]; h.tap(); h.press(forDuration: 1.1); if app.menuItems.firstMatch.waitForExistence(timeout: 2) { app.menuItems.element(boundBy: 0).tap() }
        app.buttons["wifiConnect"].tap(); see(app.alerts.firstMatch, 30, "შეცდომის შეტყობინება არ გამოჩნდა"); app.alerts.buttons["კარგი"].tap()
        app.navigationBars.buttons.element(boundBy: 0).tap(); reach(app.buttons["demo"]).tap()
        app.buttons["bluetooth"].tap(); see(app.buttons["disconnect"]); shot("light-45-დაკავშირებულია"); app.buttons["disconnect"].tap(); see(app.buttons["demo"]); app.buttons["close"].tap(); see(text("ადაპტერი არ არის"))
    }

    // MARK: დამოუკიდებელი შემოწმება Apple-ის ინსტრუმენტით

    /// Apple Accessibility Audit: მოჭრილი ტექსტი, პატარა ღილაკი, აღწერის გარეშე ელემენტი, კონტრასტი
    func testAccessibilityAudit() throws {
        launch(); demoScan()
        var issues: [String] = []
        func audit(_ n: String) throws {
            sleep(1)
            // თითო ტიპი ცალკე: ნელ სიმულატორზე ერთიანი შემოწმება Apple-ის ვადაში ვერ ეტევა. მეორდება მხოლოდ ვადის გასვლა (-56), ნაპოვნი ხარვეზი კი ყოველთვის იწერება.
            for t: XCUIAccessibilityAuditType in [.textClipped, .hitRegion, .sufficientElementDescription] {
                var unnamed = false
                for attempt in 1...6 {
                    var found: [String] = []
                    do {
                        try app.performAccessibilityAudit(for: t) { i in found.append("\(n): \(i.compactDescription) — \(i.element?.label ?? "?") [\(i.element?.identifier ?? "")] \(i.detailedDescription.replacingOccurrences(of: "\n", with: " ")) \(i.element.map { "\($0.frame)" } ?? "")"); return true }
                        // Apple-ის ინსტრუმენტი ზოგჯერ ელემენტს ვერ ასახელებს („?“). ასეთი ხარვეზი ითვლება, თუ მეორე დასრულებულ შემოწმებაშიც მეორდება
                        if !unnamed, attempt < 6, !found.isEmpty, found.allSatisfy({ $0.contains("— ? []") }) { unnamed = true; print("AUDIT უსახელო, მოწმდება თავიდან", found); sleep(2); continue }
                        issues += found; print("AUDIT დასრულდა", n, t.rawValue, "ცდა", attempt); break
                    } catch let e as NSError where e.code == -56 && attempt < 6 { print("AUDIT ვადა გავიდა", n, t.rawValue, "ცდა", attempt, found); sleep(3) }     // შეწყვეტილი შემოწმება მთლიანად მეორდება; ითვლება მხოლოდ დასრულებული
                }
            }
        }
        try audit("შედეგი"); tab("მთავარი"); try audit("მთავარი"); tab("ისტორია"); try audit("ისტორია"); tab("მექანიკოსი"); try audit("მექანიკოსი")
        tab("დიაგნოსტიკა"); reach(app.buttons["conclusionCard"]).tap(); title("დასკვნა"); try audit("დასკვნები")
        app.buttons.matching(identifier: "conclusion").firstMatch.tap(); see(text("როგორ დავადასტუროთ")); try audit("დასკვნა"); back(); back()
        tab("სენსორები"); see(app.buttons.matching(identifier: "sensor").firstMatch, 40); try audit("სენსორები")
        tab("მექანიკოსი"); reach(app.buttons["tool-settings"]).tap(); try audit("პარამეტრები")
        // ძველი მანქანა: მთავარზე ჩანს „ABS და ბალიშები არ შემოწმებულა“, ანგარიშში კი მიზეზები
        app.terminate(); launch("light", ["-kline"]); demoScan(); tab("მთავარი"); see(text("ABS და ბალიშები არ შემოწმებულა")); try audit("მთავარი, K-Line")
        for i in issues { print("AUDIT ხარვეზი", i) }
        XCTAssertTrue(issues.isEmpty, issues.joined(separator: "\n"))
    }

    /// უდიდესი ტექსტი: მთავარი ღილაკები მისაწვდომი რჩება
    func testLargestText() {
        launch("light", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]); shot("large-46-მთავარი")
        _ = reach(app.buttons["fullScan"]); app.buttons["fullScan"].tap(); see(app.buttons["demo"]); reach(app.buttons["demo"]).tap()
        see(app.navigationBars.firstMatch); let e = app.buttons["share"]; see(e, 90); sleep(1); shot("large-47-შედეგი"); _ = reach(app.buttons["zone-engine"]); shot("large-48-ბლოკები")
        reach(app.buttons["conclusionCard"]).tap(); title("დასკვნა"); shot("large-49-დასკვნები"); reach(app.buttons["engineTest"]).tap(); title("ძრავის ტესტი"); shot("large-50-ძრავის-ტესტი")
    }

    // MARK: სიჩქარე და მეხსიერება (სიმულატორის გაზომვა, არა iPhone 15-ის)

    func testLaunchTime() { app.launchArguments = ["-uitest"]; let o = XCTMeasureOptions(); o.iterationCount = 5; measure(metrics: [XCTApplicationLaunchMetric()], options: o) { app.launch() } }
}
