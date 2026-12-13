# Signed upstream RPMs: https://wiki.nobaraproject.org/secureboot
final: prev:

let
  inherit (prev) lib;

  version = "7.3.8";
  release = "${version}-201.eac.nobara.fc44.x86_64";
  nvidiaVersion = "620.85.02";

  fetch = repo: file: sha256:
    prev.fetchurl {
      url = "https://usw.nobaraproject.org/rolling/${repo}/x86_64/Packages/${builtins.substring 0 1 file}/${file}";
      inherit sha256;
    };

  rpms = [
    (fetch "linux-nobara-mainline" "kernel-eac-core-${release}.rpm"
      "f1c00883859c2108f587adc6e2c95280d205b0b618626b27d7005e9fecbb6190")

    (fetch "linux-nobara-mainline" "kernel-eac-modules-${release}.rpm"
      "5c5adb8b32204106f9dfc6a171f287711490e80fd7042fd61605726d6132dda6")

    (fetch "linux-nobara-mainline" "kmod-nvidia-prod-signed-${release}-${nvidiaVersion}-24.fc44.x86_64.rpm"
      "75eb14c188927eb17cb16b25b430f4673e55f660f2059767535afdcbcd847368")

    (fetch "nobara-updates" "grub2-efi-x64-2.12-68.fc44.x86_64.rpm"
      "66cba9e88c5c15bc82080db6ff2434d86895b169c6561d56107a78733bf387ee")

    (fetch "fedora" "shim-x64-16.1-7.x86_64.rpm"
      "4badee0c00c4c41a53f41c8a2dd566dca815ca051f1d2fba92490d0a0194f5c3")

    (fetch "nobara-updates" "nobara-eac-certs-1.2-3.fc44.noarch.rpm"
      "e1c193dc25f5f668aba3617161f913b13c0ea3a263b8b905b30055c6aaa4cf6d")
  ];

  # Extract the signed binaries without modifying their contents
  unpack = prev.runCommand "nobara-eac-${version}" {
    nativeBuildInputs = with prev; [
      libarchive
      sbsigntool
      kmod
    ];
  } ''
    mkdir work
    cd work

    for rpm in ${lib.escapeShellArgs (map toString rpms)}; do
      bsdtar -xf "$rpm"
    done

    mkdir -p "$out/lib" "$out/efi" "$out/certs"

    cp usr/share/nobara/eac/* "$out/certs/"
    cp usr/lib/efi/grub2/*/EFI/fedora/grubx64.efi "$out/efi/"
    cp usr/lib/efi/shim/*/EFI/fedora/{shimx64,mmx64}.efi "$out/efi/"

    modules=lib/modules/${release}

    sbverify --cert "$out/certs/nobara-eac-signer.crt" "$out/efi/grubx64.efi"
    sbverify --cert "$out/certs/nobara-eac-signer.crt" "$modules/vmlinuz"

    mv "$modules/vmlinuz" "$out/bzImage"
    cp "$modules/config" "$out/config"

    # Nixpkgs expects certificate marker files when aggregating modules
    touch "$modules/modules.cer"

    for module in "$modules"/updates/nobara/nvidia-prod/*.ko; do
      test "$(modinfo -F version "$module")" = ${nvidiaVersion}
      test "$(modinfo -F vermagic "$module" | cut -d' ' -f1)" = ${release}
      touch "$module.cer"
    done

    mv lib/modules "$out/lib/"
  '';

  # Expose the prebuilt kernel
  kernel = lib.makeOverridable (
    {
      features ? { },
      kernelPatches ? [ ],
      randstructSeed ? "",
    }:

    assert lib.assertMsg (
      kernelPatches == [ ] && randstructSeed == ""
    ) "The signed Nobara kernel cannot be rebuilt or patched.";

    let
      metadata = prev.linuxManualConfig {
        inherit version features kernelPatches;
        modDirVersion = release;
        configfile = "${unpack}/config";
        allowImportFromDerivation = true;
        src = null;
      };
    in
    prev.stdenvNoCC.mkDerivation {
      pname = "linux-nobara-eac";
      inherit version;

      dontUnpack = true;
      dontFixup = true;

      installPhase = ''
        mkdir -p "$out/lib/modules/${release}"
        cp ${unpack}/bzImage "$out/bzImage"
        cp -r ${unpack}/lib/modules/${release}/{kernel,modules.*} "$out/lib/modules/${release}/"
      '';

      passthru = metadata.passthru // {
        features = {
          efiBootStub = metadata.config.isYes "EFI_STUB";
          ia32Emulation = metadata.config.isYes "IA32_EMULATION";
          netfilterRPFilter = metadata.config.isEnabled "IP_NF_MATCH_RPFILTER";
        } // features;

        dev = throw "Nobara EAC accepts only upstream signed modules, not local module builds.";
      };

      meta = {
        license = lib.licenses.gpl2Only;
        platforms = [ "x86_64-linux" ];
      };
    }
  ) { };

  # Pair Nobara's signed NVIDIA modules with matching Nixpkgs userspace
  signedNvidia = prev.runCommand "nvidia-nobara-eac-${nvidiaVersion}" { } ''
    mkdir -p "$out/lib/modules/${release}"
    cp -r ${unpack}/lib/modules/${release}/updates "$out/lib/modules/${release}/"
  '';

  nvidiaUserspace = (prev.linuxPackages.nvidiaPackages.mkDriver {
    version = nvidiaVersion;
    sha256_64bit = "0d75jm1viz2dlyrsil5l1sbyyr5qa2ad2l2npnwx98qcd4g8lkby";
    useSettings = false;
    usePersistenced = false;
  }).override {
    firmware = true;
    acceptLicense = true;
  };
in
{
  nobaraEac = unpack;

  nobaraKernelPackages = (prev.linuxPackagesFor kernel).extend (
    _: _: {
      nvidiaPackages.stable = nvidiaUserspace.overrideAttrs (old: {
        passthru = old.passthru // {
          open = signedNvidia;
          mod = throw "Nobara's signed NVIDIA package requires hardware.nvidia.open = true.";
        };
      });
    }
  );
}
