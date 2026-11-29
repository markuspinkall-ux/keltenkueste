# Alternative zu build_rpm.py für Systeme mit rpmbuild.
# Vorher: Godot-Export nach build/linux/ (siehe build.sh), dann
#   rpmbuild -bb packaging/keltenkueste.spec --define "_srcdir $(pwd)"
Name:           keltenkueste
Version:        0.1.0
Release:        1%{?dist}
Summary:        Keltenküste – Kolonie-Aufbaustrategie an der keltischen Küste (Prototyp)
License:        Proprietary
ExclusiveArch:  x86_64
%global debug_package %{nil}
%global __strip /bin/true

%description
Echtzeit-Aufbaustrategie: Gründe an einer keltischen Küste eine Kolonie,
fälle Holz, fördere Gold, jage Wild und errichte Gebäude. Prototyp.

%install
install -Dm755 %{_srcdir}/build/linux/keltenkueste.x86_64 %{buildroot}/opt/keltenkueste/keltenkueste.x86_64
install -Dm644 %{_srcdir}/build/linux/keltenkueste.pck    %{buildroot}/opt/keltenkueste/keltenkueste.pck
install -Dm755 %{_srcdir}/packaging/keltenkueste.sh       %{buildroot}%{_bindir}/keltenkueste
install -Dm644 %{_srcdir}/packaging/keltenkueste.desktop  %{buildroot}%{_datadir}/applications/keltenkueste.desktop
install -Dm644 %{_srcdir}/packaging/icons/256.png         %{buildroot}%{_datadir}/icons/hicolor/256x256/apps/keltenkueste.png
install -Dm644 %{_srcdir}/packaging/icons/512.png         %{buildroot}%{_datadir}/icons/hicolor/512x512/apps/keltenkueste.png
install -Dm644 %{_srcdir}/packaging/LICENSES.txt          %{buildroot}%{_datadir}/licenses/%{name}/LICENSES.txt

%files
/opt/keltenkueste
%{_bindir}/keltenkueste
%{_datadir}/applications/keltenkueste.desktop
%{_datadir}/icons/hicolor/256x256/apps/keltenkueste.png
%{_datadir}/icons/hicolor/512x512/apps/keltenkueste.png
%license %{_datadir}/licenses/%{name}/LICENSES.txt
