#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
binary="$(mktemp "${TMPDIR:-/tmp}/SimpleScreenShotChecks.XXXXXX")"
trap 'rm -f "$binary"' EXIT
xcrun swiftc -parse-as-library -swift-version 5 \
    SimpleScreenShot/Models/Screenshot.swift \
    SimpleScreenShot/Capture/CaptureGeometry.swift \
    SimpleScreenShot/Capture/CaptureOverlayController.swift \
    SimpleScreenShot/Capture/SelectionOverlayView.swift \
    SimpleScreenShot/Capture/RegionAnnotationToolbar.swift \
    SimpleScreenShot/Views/ToolIconLabel.swift \
    SimpleScreenShot/Services/ScreenColorPicker.swift \
    SimpleScreenShot/Services/TextRecognitionService.swift \
    SimpleScreenShot/Editor/AnnotationDocument.swift \
    SimpleScreenShot/Editor/AnnotationCanvas.swift \
    SimpleScreenShot/Services/SaveLocationService.swift \
    SimpleScreenShot/Services/ScreenExtensions.swift \
    SimpleScreenShot/Services/ImageExportService.swift \
    SimpleScreenShot/Services/ClipboardHistoryService.swift \
    SimpleScreenShot/Services/ScreenshotHistoryService.swift \
    SimpleScreenShot/Services/ShortcutManager.swift \
    SimpleScreenShot/Services/UpdateChecker.swift \
    Tests/IntegrationChecks.swift -o "$binary"
"$binary"
