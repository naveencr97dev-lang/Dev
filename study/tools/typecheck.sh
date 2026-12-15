#!/usr/bin/env bash
# Type-checks the whole Recall app on Linux against SwiftUI/UIKit/PDFKit stand-ins.
# Usage (repo root or anywhere):  study/tools/typecheck.sh
# Reuses the shared stubs in tools/typecheck/ plus Recall's extras in study/tools/stubs/.
set -euo pipefail
cd "$(dirname "$0")/../.."
export PATH=/opt/swift/usr/bin:$PATH
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT
X=study/tools/stubs

swiftc -parse-as-library -emit-module -module-name UniformTypeIdentifiers -emit-module-path "$OUT/UniformTypeIdentifiers.swiftmodule" \
  $X/UniformTypeIdentifiers.swift

swiftc -parse-as-library -emit-module -module-name UIKit -emit-module-path "$OUT/UIKit.swiftmodule" \
  tools/typecheck/UIKit.swift $X/UIKitExtra.swift
swiftc -parse-as-library -emit-module -module-name SwiftUI -emit-module-path "$OUT/SwiftUI.swiftmodule" \
  tools/typecheck/SwiftUI.swift $X/SwiftUIExtra.swift -I "$OUT"
swiftc -parse-as-library -emit-module -module-name PDFKit -emit-module-path "$OUT/PDFKit.swiftmodule" \
  -I "$OUT" $X/PDFKit.swift

swiftc -parse-as-library -emit-module -module-name WebKit -emit-module-path "$OUT/WebKit.swiftmodule" \
  -I "$OUT" $X/WebKit.swift

FILES=( $(find study/Sources -name '*.swift' | sort) )
swiftc -typecheck -parse-as-library -swift-version 5 -I "$OUT" "${FILES[@]}"
echo "typecheck OK (${#FILES[@]} files, the whole Recall app)"
