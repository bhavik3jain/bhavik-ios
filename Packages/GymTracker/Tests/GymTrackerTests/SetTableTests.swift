import Foundation
import SwiftData
import Testing
@testable import GymTracker

private let us = Locale(identifier: "en_US")
private let german = Locale(identifier: "de_DE")

// MARK: - Writing a set

@Test func aSetIsWrittenWithWhateverItHas() {
    #expect(SetFormat.text(SetFigures(weight: 135, reps: 8), locale: us) == "135 lb × 8")
    #expect(SetFormat.text(SetFigures(weight: 137.5, reps: 8), locale: us) == "137.5 lb × 8")
    #expect(SetFormat.text(SetFigures(reps: 8), locale: us) == "8 reps")
    #expect(SetFormat.text(SetFigures(reps: 1), locale: us) == "1 rep")
    #expect(SetFormat.text(SetFigures(weight: 135), locale: us) == "135 lb")
    #expect(SetFormat.text(.blank, locale: us) == "Not logged", "A blank set used to read 0 × 0")
}

@Test func aSetIsWrittenInTheLocalesOwnUnitAndNumbers() {
    #expect(SetFormat.text(SetFigures(weight: 62.5, reps: 5), locale: german) == "62,5 kg × 5")
    #expect(SetFormat.text(SetFigures(weight: 60, reps: 5), unit: .pounds, locale: german) == "60 lb × 5")
}

@Test func onlyUSMeasuringLocalesAreInPounds() {
    #expect(WeightUnit.current(us) == .pounds)
    #expect(WeightUnit.current(german) == .kilograms)
    #expect(WeightUnit.current(Locale(identifier: "en_GB")) == .kilograms)
    #expect(WeightUnit.current(Locale(identifier: "en_CA")) == .kilograms)
}

@Test func lastTimeIsWrittenShortWithADashForNothing() {
    #expect(SetFormat.lastTime(SetFigures(weight: 135, reps: 8), locale: us) == "135 × 8")
    #expect(SetFormat.lastTime(SetFigures(reps: 12), locale: us) == "12 reps")
    #expect(SetFormat.lastTime(SetFigures(weight: 135), locale: us) == "135 lb")
    #expect(SetFormat.lastTime(nil, locale: us) == "–")
    #expect(SetFormat.lastTime(.blank, locale: us) == "–")
}

// MARK: - Reading what's typed

@Test func aWeightReadsInTheLocaleItsShownIn() {
    #expect(SetFormat.parseWeight("137.5", locale: us) == 137.5)
    #expect(SetFormat.parseWeight("62,5", locale: german) == 62.5, "Double(\"62,5\") is nil, so a half-kilo was thrown away")
    for weight in [0.5, 2.5, 62.5, 135, 1_000, 1_234.25] {
        for locale in [us, german, Locale(identifier: "fr_FR"), Locale(identifier: "ar_EG")] {
            let shown = SetFormat.editable(weight, locale: locale)
            #expect(SetFormat.parseWeight(shown, locale: locale) == weight, "\(shown) in \(locale.identifier)")
        }
    }
    #expect(SetFormat.editable(1_000, locale: us) == "1000")
    #expect(SetFormat.editable(1_000, locale: german) == "1000")
}

@Test func halfTypedWeightsReadAsFarAsTheyGo() {
    #expect(SetFormat.parseWeight("135.", locale: us) == 135)
    #expect(SetFormat.parseWeight(".5", locale: us) == 0.5)
    #expect(SetFormat.parseWeight(" 135 ", locale: us) == 135)
    #expect(SetFormat.parseWeight("0", locale: us) == 0)
}

@Test func theOtherSeparatorIsADecimalUnlessItGroupsThousands() {
    #expect(SetFormat.parseWeight("62.5", locale: german) == 62.5, "A US keyboard on a German Mac")
    #expect(SetFormat.parseWeight("62,5", locale: us) == 62.5)
    #expect(SetFormat.parseWeight("1,000", locale: us) == 1_000)
    #expect(SetFormat.parseWeight("1.000", locale: german) == 1_000)
}

@Test func whatIsntAFigureIsNotRead() {
    for text in ["", " ", ".", "-20", "12a", "1.2.3", "1e3", "135 lb"] {
        #expect(SetFormat.parseWeight(text, locale: us) == nil, "\(text)")
    }
    #expect(SetFormat.parseReps("12") == 12)
    for text in ["", "8.5", "-3", "eight", "99999999999999999999"] {
        #expect(SetFormat.parseReps(text) == nil, "\(text)")
    }
}

// MARK: - A field being typed in

@Test func everyKeystrokeIsStored() {
    var field = FigureField<Double>.weight(locale: us)
    var stored = 0.0
    field.show(stored)
    #expect(field.text == "")

    field.begin(stored)
    for (text, expected) in [("1", 1.0), ("13", 13), ("137", 137), ("137.", 137), ("137.5", 137.5)] {
        stored = field.type(text, replacing: stored)
        #expect(stored == expected, "Finish straight from the field used to drop it")
        #expect(field.text == text, "Never tidied under the fingers")
    }
    field.end(stored)
    #expect(field.text == "137.5")
    #expect(stored == 137.5)
}

@Test func focusClearsTheFieldAndLeavingItUntouchedPutsItBack() {
    var field = FigureField<Double>.weight(locale: us)
    field.show(135)
    field.begin(135)
    #expect(field.text == "")
    #expect(field.heldText == "135", "Its placeholder meanwhile")
    field.end(135)
    #expect(field.text == "135")
    #expect(field.heldText == nil)
}

@Test func emptyingTheFieldRestoresWhatItHadNotTheLastKeystroke() {
    var field = FigureField<Double>.weight(locale: us)
    var stored = 120.0
    field.show(stored)
    field.begin(stored)
    for text in ["1", "13", "135", "13", "1", ""] {
        stored = field.type(text, replacing: stored)
    }
    #expect(stored == 120, "135 deleted back to nothing must not leave 1, even before focus goes")
    field.end(stored)
    #expect(field.text == "120")

    // The same from a field that had nothing: back to nothing, not 1.
    var blank = FigureField<Int>.reps(locale: us)
    var reps = 0
    blank.begin(reps)
    for text in ["1", "12", "1", ""] {
        reps = blank.type(text, replacing: reps)
    }
    blank.end(reps)
    #expect(reps == 0)
    #expect(blank.text == "")
}

@Test func whatDoesntReadLeavesTheFigureTheFieldHad() {
    var field = FigureField<Double>.weight(locale: us)
    var stored = 135.0
    field.show(stored)
    field.begin(stored)
    stored = field.type("14", replacing: stored)
    stored = field.type("14x", replacing: stored)
    field.end(stored)
    #expect(stored == 135)
    #expect(field.text == "135")
}

@Test func aModelChangeShowsOnlyInAFieldNotBeingTypedIn() {
    var field = FigureField<Double>.weight(locale: us)
    field.show(135)
    field.show(140)
    #expect(field.text == "140")
    field.begin(140)
    _ = field.type("1", replacing: 140)
    field.show(1)
    #expect(field.text == "1")
}

@Test func aFigureThatChangedMeanwhileShowsOnceFocusLeaves() {
    // The same workout open on the phone and the Mac.
    var field = FigureField<Double>.weight(locale: us)
    field.show(135)
    field.begin(135)
    field.show(140)
    #expect(field.text == "")
    field.end(140)
    #expect(field.text == "140", "It went back to 135, which the model no longer had")
}

@Test func textHandedOverAgainAfterFocusHasGoneIsNotAnEdit() {
    var field = FigureField<Double>.weight(locale: us)
    field.begin(0)
    let stored = field.type("135", replacing: 0)
    field.end(stored)
    #expect(field.type("135", replacing: stored) == 135)
    #expect(!field.isEditing)
}

@Test func fieldsWorkWithACommaDecimal() {
    var field = FigureField<Double>.weight(locale: german)
    field.show(62.5)
    #expect(field.text == "62,5")
    field.begin(62.5)
    #expect(field.type("65,0", replacing: 62.5) == 65)
    field.end(65)
    #expect(field.text == "65")
}

// MARK: - Ticking

@Test func tickingAnEmptySetTakesThePlaceholder() {
    var entry = SetEntry(locale: us)
    entry.show(.blank)
    let last = SetFigures(weight: 135, reps: 8)
    #expect(entry.ticked(stored: .blank, placeholder: last) == last)
    #expect(entry.ticked(stored: .blank, placeholder: .blank) == .blank)
}

@Test func aTypedFigureWinsOverThePlaceholder() {
    let last = SetFigures(weight: 135, reps: 8)
    var entry = SetEntry(locale: us)
    entry.weight.begin(0)
    let weight = entry.weight.type("140", replacing: 0)
    let stored = SetFigures(weight: weight)
    entry.end(stored)
    #expect(entry.ticked(stored: stored, placeholder: last) == SetFigures(weight: 140, reps: 8))
}

@Test func aTypedZeroIsAFigureToo() {
    // Pull-ups with a belt last time and without one today.
    let last = SetFigures(weight: 25, reps: 8)
    var entry = SetEntry(locale: us)
    entry.weight.begin(0)
    _ = entry.weight.type("0", replacing: 0)
    entry.reps.begin(0)
    let reps = entry.reps.type("10", replacing: 0)
    let stored = SetFigures(reps: reps)
    entry.end(stored)
    entry.show(stored)
    #expect(entry.weight.text == "0")
    #expect(entry.ticked(stored: stored, placeholder: last) == SetFigures(reps: 10))
}

@Test func untickingTakesBackWhatTheTickFilledIn() {
    let last = SetFigures(weight: 135, reps: 8)
    var ticks = FilledTicks<Int>()
    ticks.tick(1, from: .blank, to: last)
    #expect(ticks.untick(1, stored: last) == .blank, "Left in, Finish counted a set nobody did")
    #expect(ticks.untick(1, stored: last) == last, "Only the once")

    // Only the reps were filled in; the weight was typed.
    let typed = SetFigures(weight: 140)
    ticks.tick(1, from: typed, to: SetFigures(weight: 140, reps: 8))
    #expect(ticks.untick(1, stored: SetFigures(weight: 140, reps: 8)) == typed)
}

@Test func untickingLeavesFiguresThatWereTyped() {
    let last = SetFigures(weight: 135, reps: 8)
    var ticks = FilledTicks<Int>()
    ticks.tick(1, from: .blank, to: last)
    ticks.tick(2, from: last, to: last)
    let corrected = SetFigures(weight: 135, reps: 6)
    #expect(ticks.untick(1, stored: corrected) == corrected, "Corrected after the tick, so they're the person's own")
    #expect(ticks.untick(2, stored: last) == last, "Typed, and the same as last time's")
    #expect(ticks.untick(3, stored: last) == last, "Ticked before the table was opened")
}

@Test func tickingAgainDoesntTakeAWeightTheSetWasDoneWithout() {
    let last = SetFigures(weight: 25, reps: 8)
    let done = SetFigures(reps: 10)
    var entry = SetEntry(locale: us)
    entry.show(done)
    #expect(entry.weight.text == "")
    entry.unticked(placeholder: last)
    #expect(entry.weight.text == "0")
    #expect(entry.ticked(stored: done, placeholder: last) == done)

    // Nothing to mistake it for, so nothing to write out.
    var dips = SetEntry(locale: us)
    dips.show(done)
    dips.unticked(placeholder: SetFigures(reps: 8))
    #expect(dips.weight.text == "")
}

// MARK: - Placeholders

private func figures(_ pairs: (Double, Int)...) -> [SetFigures] {
    pairs.map { SetFigures(weight: $0.0, reps: $0.1) }
}

private func rows(_ sets: [SetFigures], ticked: Set<Int> = [], lastTime: [SetFigures]) -> [LastTime] {
    LastTime.rows(for: sets.enumerated().map { ($1, ticked.contains($0)) }, lastTime: lastTime)
}

@Test func setsMatchLastTimeByPosition() {
    let last = figures((135, 8), (140, 6))
    let result = rows([.blank, .blank], lastTime: last)
    #expect(result.map(\.figures) == last)
    #expect(result.map(\.placeholder) == last)
    // Whatever this workout's first set is, the second still goes by last
    // time's second.
    #expect(rows(figures((200, 3), (0, 0)), lastTime: last)[1].placeholder == last[1])
}

@Test func setsPastLastTimesCountFollowTheOneAboveThenLastTimesLast() {
    let last = figures((135, 8), (140, 6))
    let untouched = rows([.blank, .blank, .blank, .blank], lastTime: last)
    #expect(untouched[2].figures == nil)
    #expect(untouched[2].placeholder == last[1])
    #expect(untouched[3].placeholder == last[1])

    let typed = rows(figures((135, 8), (145, 5), (0, 0), (0, 0)), ticked: [0, 1], lastTime: last)
    #expect(typed[2].placeholder == SetFigures(weight: 145, reps: 5))
    #expect(typed[3].placeholder == SetFigures(weight: 145, reps: 5))

    // Only a weight typed above so far: its reps are still last time's.
    let half = rows(figures((135, 8), (145, 0), (0, 0)), ticked: [0], lastTime: last)
    #expect(half[2].placeholder == SetFigures(weight: 145, reps: 6))
}

@Test func withNoLastTimeASetFollowsTheOneAbove() {
    let result = rows(figures((95, 10), (0, 0), (0, 0)), lastTime: [])
    #expect(result.map(\.figures) == [nil, nil, nil])
    #expect(result.map(\.placeholder) == [.blank] + figures((95, 10), (95, 10)))
    #expect(rows([], lastTime: figures((95, 10))).isEmpty)
}

@Test func aSetLeftBlankLastTimeHasNoFiguresToShow() {
    let result = rows([.blank, .blank, .blank], lastTime: figures((135, 8), (0, 0), (0, 0)))
    #expect(result.map(\.figures) == [SetFigures(weight: 135, reps: 8), nil, nil])
    #expect(result.map(\.placeholder) == figures((135, 8), (135, 8), (135, 8)))
}

@Test func aTickedSetWithoutWeightPassesOnNoWeight() {
    // Two sets with a belt last time; today's second was done without, so a
    // third is suggested without.
    let result = rows(figures((25, 8), (0, 8), (0, 0)), ticked: [0, 1], lastTime: figures((25, 8), (25, 8)))
    #expect(result[2].placeholder == SetFigures(reps: 8))
}

// MARK: - Best set

@Test func bestSetIsHeaviestThenMostReps() {
    #expect(SetFigures.best(of: figures((135, 5), (135, 8), (135, 6), (130, 12))) == SetFigures(weight: 135, reps: 8))
    #expect(SetFigures.best(of: figures((0, 9), (0, 12), (0, 10))) == SetFigures(reps: 12))
    #expect(SetFigures.best(of: [.blank, .blank]) == nil)
    #expect(SetFigures.best(of: []) == nil)
}
