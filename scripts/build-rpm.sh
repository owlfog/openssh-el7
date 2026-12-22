#!/usr/bin/env bash
set -euo pipefail

[[ "$OPENSSH_RELEASE" =~ ^[1-9][0-9]*$ && "$BUILD_JOBS" =~ ^[1-9][0-9]*$ ]]
top="$PWD/build/rpmbuild"
mkdir -p "$top"/{BUILD,BUILDROOT,RPMS,SOURCES,SPECS,SRPMS}
while read -r hash file; do
  cp "build/cache/$file" "$top/SOURCES/"
done < packaging/SHA256SUMS
(cd "$top/SOURCES" && sha256sum -c /work/packaging/SHA256SUMS)
cp packaging/SOURCES/* "$top/SOURCES/"
sed "s/@RELEASE@/$OPENSSH_RELEASE/g" packaging/SPECS/ssh10.spec.in > "$top/SPECS/ssh10.spec"

rpmbuild --define "_topdir $top" --define "dist .el7" \
  --define "_smp_mflags -j$BUILD_JOBS" -ba "$top/SPECS/ssh10.spec"

mkdir -p dist/{rpms,srpms}
rm -f dist/{rpms,srpms}/ssh10-*.rpm
version=$(awk '/^Version:/ { print $2 }' "$top/SPECS/ssh10.spec")
nvr="$version-$OPENSSH_RELEASE.el7.rhcustom"
cp "$top/RPMS/x86_64"/ssh10{,-server}-"$nvr".x86_64.rpm dist/rpms/
cp "$top/SRPMS/ssh10-$nvr.src.rpm" dist/srpms/
(cd dist && sha256sum rpms/*.rpm srpms/*.rpm > SHA256SUMS)
rpm -qpi dist/rpms/*.rpm
