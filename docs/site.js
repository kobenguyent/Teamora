(() => {
  const REPO = "kobenguyent/Teamora";

  // 1. Theme toggle (Dark / Light)
  const root = document.documentElement;
  const savedTheme = localStorage.getItem("teamora-theme");
  if (savedTheme === "light" || savedTheme === "dark") {
    root.setAttribute("data-theme", savedTheme);
  } else if (window.matchMedia && window.matchMedia("(prefers-color-scheme: light)").matches) {
    root.setAttribute("data-theme", "light");
  }

  const themeBtn = document.getElementById("theme-toggle");
  const syncThemeIcon = () => {
    if (!themeBtn) return;
    const isLight = root.getAttribute("data-theme") === "light";
    themeBtn.textContent = isLight ? "🌙" : "☀️";
    themeBtn.title = isLight ? "Switch to dark mode" : "Switch to light mode";
  };
  syncThemeIcon();

  if (themeBtn) {
    themeBtn.addEventListener("click", () => {
      const next = root.getAttribute("data-theme") === "light" ? "dark" : "light";
      root.setAttribute("data-theme", next);
      localStorage.setItem("teamora-theme", next);
      syncThemeIcon();
    });
  }

  // 2. Copy-to-clipboard buttons for code blocks
  document.querySelectorAll(".code-block").forEach((block) => {
    const pre = block.querySelector("pre");
    if (!pre) return;
    const btn = document.createElement("button");
    btn.className = "copy-btn";
    btn.type = "button";
    btn.textContent = "Copy";
    btn.addEventListener("click", async () => {
      try {
        await navigator.clipboard.writeText(pre.innerText.trim());
        btn.textContent = "Copied!";
        setTimeout(() => { btn.textContent = "Copy"; }, 1600);
      } catch {
        btn.textContent = "Failed";
        setTimeout(() => { btn.textContent = "Copy"; }, 1600);
      }
    });
    block.appendChild(btn);
  });

  // 3. Interactive workspace switcher inside the hero macOS mockup
  const workspaceData = {
    work: {
      name: "Acme Engineering",
      channel: "#ios-macos-platform",
      sender: "Sarah Chen",
      msg1: "Just tested Teamora on macOS — WebRTC screen sharing + native Notification Center banners work cleanly and RAM usage is way down!",
      msg2: "Switching between our Corp tenant and Client tenant with ⌥⌘2 without getting logged out is a huge quality-of-life win."
    },
    client: {
      name: "Contoso Client",
      channel: "#release-readiness",
      sender: "Marcus Reid",
      msg1: "Can we hop on the architecture review call? I dropped the msteams:// link in the thread.",
      msg2: "Already joined via ⇧⌘J — Keep Awake kicked in automatically so my MacBook won't sleep during the demo."
    },
    personal: {
      name: "Personal Teams",
      channel: "Family & Friends",
      sender: "Alex Nguyen",
      msg1: "Weekend hike plans synced in Calendar! Ready for Saturday morning?",
      msg2: "Yep! Quiet Hours mutes Work notifications after 9 PM while keeping Personal accessible."
    }
  };

  document.querySelectorAll("[data-ws-preview]").forEach((avatar) => {
    avatar.addEventListener("click", () => {
      const key = avatar.getAttribute("data-ws-preview");
      const info = workspaceData[key];
      if (!info) return;
      document.querySelectorAll("[data-ws-preview]").forEach((el) => el.classList.remove("active"));
      avatar.classList.add("active");
      const setTxt = (id, val) => {
        const el = document.getElementById(id);
        if (el) el.textContent = val;
      };
      setTxt("mock-ws-name", info.name);
      setTxt("mock-channel-name", info.channel);
      setTxt("mock-sender", info.sender);
      setTxt("mock-msg-1", info.msg1);
      setTxt("mock-msg-2", info.msg2);
    });
  });

  // 4. Live GitHub Releases download hydration
  const downloadBtn = document.getElementById("latest-dmg-btn");
  const versionPill = document.getElementById("latest-version-pill");
  const releaseMeta = document.getElementById("latest-release-meta");

  if (downloadBtn || versionPill) {
    fetch(`https://api.github.com/repos/${REPO}/releases/latest`, {
      headers: { Accept: "application/vnd.github+json" }
    })
      .then((res) => (res.ok ? res.json() : null))
      .then((release) => {
        if (!release || !release.tag_name) return;
        const dmg = (release.assets || []).find((a) => a.name.toLowerCase().endsWith(".dmg"));
        const zip = (release.assets || []).find((a) => a.name.toLowerCase().endsWith(".zip"));
        if (versionPill) {
          versionPill.textContent = `Latest Release: ${release.tag_name} • Universal (Apple Silicon & Intel)`;
        }
        if (downloadBtn && (dmg || zip)) {
          const target = dmg || zip;
          downloadBtn.href = target.browser_download_url;
          downloadBtn.textContent = `Download ${release.tag_name} (.${target.name.endsWith(".dmg") ? "dmg" : "zip"})`;
        }
        if (releaseMeta) {
          const date = release.published_at ? new Date(release.published_at).toLocaleDateString() : "";
          releaseMeta.innerHTML = `<span>macOS 14+ Universal</span><span>•</span><span>SHA-256 Verified Auto-Updates</span>${date ? `<span>•</span><span>Published ${date}</span>` : ""}`;
        }
      })
      .catch(() => {
        // Keep graceful static fallback linking directly to GitHub Releases
      });
  }
})();
