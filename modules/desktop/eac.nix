/*
  Nobara EAC on NixOS

  One-time setup:
  1. Enable TPM 2.0 and IOMMU; leave Secure Boot disabled initially.
  2. Back up firmware keys and save your BitLocker recovery key if applicable.
     nix-shell -p efitools --run 'mkdir -p ~/firmware-keys-backup && cd ~/firmware-keys-backup && for key in PK KEK db dbx; do sudo "$(command -v efi-readvar)" -v "$key" -o "$key.esl" || exit 1; done'
  3. Generate signing keys if needed: sudo sbctl create-keys
  4. Set eac.enable=true and rebuild.
  5. Export your public signing certificate:
     sudo openssl x509 -in /var/lib/sbctl/keys/db/db.pem -outform DER -out /boot/nixos-db.der
  6. Append nixos-db.der to firmware db, preserving OEM/Microsoft keys.
     Do not enroll your personal certificate in MOK.
  7. Register the signed shim (assuming /boot is the ESP):
     sudo efibootmgr --create-only --disk "/dev/$(lsblk -ndo PKNAME "$(findmnt -nro SOURCE /boot)")" --part "$(lsblk -ndo PARTN "$(findmnt -nro SOURCE /boot)")" --label "NixOS (Signed GRUB)" --loader '\EFI\nixos-eac\shimx64.efi'
  8. Enroll Nobara's EAC CA:
     sudo mokutil --import /etc/nobara-eac/nobara-eac-ca.der
  9. Boot through the signed shim and confirm enrollment in MokManager.
  10. Enable Secure Boot, test all profiles, and make signed GRUB the default.

  If firmware db enrollment fails, consult the manufacturer's procedure.
  If booting fails, disable Secure Boot without resetting the keys and use the original unsigned GRUB entry.
*/

{
  config,
  lib,
  pkgs,
  inputs,
  ...
}:

{
  imports = [ inputs.chaotic-nyx.nixosModules.cachyos-eac ];

  options.eac.enable = lib.mkEnableOption "Nobara's signed EAC kernel and GRUB";

  config = lib.mkIf config.eac.enable {
    assertions = [
      {
        assertion =
          pkgs.stdenv.hostPlatform.system == "x86_64-linux"
          && config.boot.loader.grub.enable
          && config.boot.loader.grub.efiSupport
          && !config.legacyBootloader.enable;
        message = "EAC requires x86_64 UEFI GRUB.";
      }
    ];

    # Use chaotic-nyx's patched EAC service
    chaotic.cachyos-eac.service.enable = true;

    nixpkgs.overlays = [ (import ../../overlays/packages/nobara.nix) ];

    environment.etc."nobara-eac".source = "${pkgs.nobaraEac}/certs";

    boot.loader.grub = {
      copyKernels = true;
      extraGrubInstallArgs = [ "--no-nvram" ];
      font = null;
      splashImage = null;

      extraInstallCommands = ''
        export PATH=${lib.makeBinPath (with pkgs; [
          coreutils
          util-linux
          sbsigntool
          sbctl
        ])}:$PATH

        esp=${lib.escapeShellArg config.boot.loader.efi.efiSysMountPoint}
        efi="$esp/EFI/nixos-eac"
        nobara=${pkgs.nobaraEac}

        uuid=$(findmnt -nro UUID --mountpoint "$esp")
        test -n "$uuid"

        # Install the signed bootloader alongside the original GRUB
        install -d "$efi"
        for image in shimx64.efi grubx64.efi mmx64.efi; do
          install -m644 "$nobara/efi/$image" "$efi/$image.tmp"
          mv -f "$efi/$image.tmp" "$efi/$image"
        done

        # Redirect Nobara GRUB to the NixOS-generated menu
        cat > "$efi/grub.cfg.tmp" <<EOF
        search --fs-uuid --set=dev $uuid
        set prefix=(\$dev)/grub
        configfile \$prefix/grub.cfg
        EOF
        mv -f "$efi/grub.cfg.tmp" "$efi/grub.cfg"

        # Sign normal kernels without modifying upstream EAC signatures
        for kernel in "$esp"/kernels/*-bzImage; do
          case "$kernel" in
            *-linux-nobara-eac-*-bzImage) continue ;;
          esac

          if ! sbverify --cert "$nobara/certs/nobara-eac-signer.crt" "$kernel" >/dev/null 2>&1; then
            sbctl sign "$kernel"
          fi
        done
      '';
    };

    # Embed local module certificates in normal kernels for Secure Boot
    system.systemBuilderCommands = lib.mkIf config.cachyosKernel.enable (
      let
        image = config.boot.kernelPackages.rebuildImage {
          modulesTree = config.system.modulesTree;
        };
      in
      lib.mkAfter ''
        ln -sf ${image}/${config.system.boot.loader.kernelFile} $out/kernel
      ''
    );

    specialisation.eac.configuration = { config, pkgs, ... }: {
      cachyosKernel.enable = lib.mkForce false;

      boot.kernelPackages = lib.mkForce pkgs.nobaraKernelPackages;
      boot.kernelParams = lib.mkAfter [
        "lockdown=integrity"
        "module.sig_enforce=1"
        "intel_iommu=on"
        "iommu.passthrough=0"
        "sysctl.kernel.kexec_load_disabled=1"
      ];
      boot.resumeDevice = lib.mkForce "";

      security.lsm = lib.mkForce [
        "landlock"
        "lockdown"
        "yama"
        "integrity"
        "bpf"
      ];

      hardware.nvidia = lib.mkIf config.nvidia.enable {
        open = lib.mkForce true;
        nvidiaSettings = lib.mkForce false;
        package = lib.mkForce config.boot.kernelPackages.nvidiaPackages.stable;
      };
    };
  };
}
