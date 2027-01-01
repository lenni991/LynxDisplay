#!/bin/zsh
# Include only the reviewed project files. Normalise order, permissions and times.
set -euo pipefail
cd "${0:A:h}/.."
mkdir -p .build dist
stage=$(mktemp -d "$PWD/.build/sources.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
version=$(plutil -extract CFBundleShortVersionString raw Assets/Info.plist)
[[ "$version" == <->.<->.<-> ]] || exit 1
name="LynxDisplay-$version"
export LC_ALL=C TZ=UTC
files=(.gitignore .github/workflows/*.yml LICENSE README.md PRIVACY.md SECURITY.md docs/*.md
  build.sh test.sh Assets/Info.plist Sources/LynxDisplay/*.swift Scripts/*.{swift,sh}
  Tests/*.swift Design/{Lynx-dark,Lynx-light,Lynx-colour,Marks,Switcher,Lynx,Brightness}.png)
for file in "${files[@]}"; do
  [[ -f "$file" && ! -L "$file" ]] || exit 1
  mkdir -p "$stage/$name/${file:h}"
  dest="$stage/$name/$file"
  cp -X "$file" "$dest"
  if [[ "$file" == *.sh ]]; then chmod 755 "$dest"; else chmod 644 "$dest"; fi
  touch -t 200001010000.00 "$dest"
done
(cd "$stage" && find "$name" -type f | sort | /usr/bin/zip -q -X source.zip -@)
mv "$stage/source.zip" "dist/$name-source.zip"
(cd dist && shasum -a 256 "$name-source.zip" > "$name-source.zip.sha256")
echo "Source ready in dist/$name-source.zip"
