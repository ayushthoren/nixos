# Detect Fortnite from cmdline when EAC blocks access to its executable path
final: prev: {
  vesktop = prev.vesktop.overrideAttrs (old: {
    postPatch = (old.postPatch or "") + ''
      substituteInPlace packages/discord-rpc/src/games.ts \
        --replace-fail 'import { readFile, stat, writeFile }' 'import { readdir, readFile, stat, writeFile }' \
        --replace-fail 'const running = await native.getRunningGames();' \
          'const running = await native.getRunningGames();
                const executable = "fortniteclient-win64-shipping.exe";
                const fortnite = database.find(g => g.executables?.some(e =>
                    e.os === "win32" && !e.is_launcher && e.name === executable));
                if (process.platform === "linux" && fortnite && !running.some(g => g.id === fortnite.id)) {
                    await Promise.all((await readdir("/proc")).filter(pid => /^\d+$/.test(pid)).map(async pid => {
                        try {
                            const cmdline = await readFile(`/proc/''${pid}/cmdline`, "utf8");
                            const path = cmdline.split("\0", 1)[0].replaceAll("\\", "/").toLowerCase();
                            if (path.split("/").pop() === executable && !running.some(g => g.id === fortnite.id))
                                running.push({ id: fortnite.id, name: fortnite.name, pid: Number(pid), path });
                        } catch {}
                    }));
                }'
    '';
  });
}
