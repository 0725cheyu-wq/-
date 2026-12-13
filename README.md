# PersonalFinanceApp

A personal iOS finance and investment management app built with SwiftUI.

## Current status

This repository contains the initial SwiftUI application skeleton:
- Five tabs: Overview, Transactions, Investments, Credit Cards, and Settings
- Navy and champagne-gold visual theme
- Initial overview layout with asset categories and monthly summary placeholders
- XcodeGen project definition

The interface is an early scaffold. It does not yet persist transactions, connect to Supabase, retrieve market quotes, or calculate financial balances.

## Build

The project is configured for iOS 17 or later. Generate an Xcode project with [XcodeGen](https://github.com/yonaskolb/XcodeGen) using:

```sh
xcodegen generate
```

Then open `PersonalFinanceApp.xcodeproj` in Xcode and build the `PersonalFinanceApp` scheme.

## Source layout

- `Sources/PersonalFinanceAppApp.swift` — app entry point
- `Sources/ContentView.swift` — five-tab interface and initial overview
- `Sources/Theme/AppTheme.swift` — shared colors
- `project.yml` — XcodeGen project configuration

## Important

No build or simulator test has been run yet. A Mac or compatible cloud macOS build environment is still required to compile and sign a native iOS app.
