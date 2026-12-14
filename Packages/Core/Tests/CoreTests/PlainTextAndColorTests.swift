import Foundation
import SwiftUI
import Testing
@testable import Core

// MARK: - Plain text editor

@Test func theEndOfALineIsFoundInUTF16() {
    let text = "Pan:\n* 2 🥚 eggs\r\n* salt"
    #expect(PlainTextEditor.endOfLine(0, in: text) == 4)
    // An emoji is two UTF-16 units, and "\r\n" isn't part of the line.
    #expect(PlainTextEditor.endOfLine(1, in: text) == 5 + "* 2 🥚 eggs".utf16.count)
    #expect(PlainTextEditor.endOfLine(2, in: text) == text.utf16.count)
    #expect(PlainTextEditor.endOfLine(9, in: text) == text.utf16.count, "A line it hasn't got is the end")
    #expect(PlainTextEditor.endOfLine(0, in: "") == 0)
}

// MARK: - Colours

@MainActor
@Test func aColourCanDifferInLightAndDark() {
    let colour = Color(light: Color(hex: 0xA31A21), dark: Color(hex: 0xD44246))

    var environment = EnvironmentValues()
    environment.colorScheme = .light
    #expect(bytes(colour.resolve(in: environment)) == [0xA3, 0x1A, 0x21])
    environment.colorScheme = .dark
    #expect(bytes(colour.resolve(in: environment)) == [0xD4, 0x42, 0x46])
}

private func bytes(_ colour: Color.Resolved) -> [Int] {
    [colour.red, colour.green, colour.blue].map { Int(($0 * 255).rounded()) }
}
