# Homebrew tap v soukromém repu: viz README (Instalace přes brew).
# Stahuje CAD3D-macOS.zip z větve install-files přes GitHub API; potřebuje HOMEBREW_GITHUB_API_TOKEN (např. $(gh auth token)).
cask "cad3d" do
  version "1.0"
  sha256 :no_check   # zip se při každém sestavení v CI vytváří znovu

  url "https://api.github.com/repos/ottocmdmaster/CAD3D/contents/CAD3D-macOS.zip?ref=install-files",
      header: [
        "Accept: application/vnd.github.raw",
        "Authorization: token #{ENV.fetch("HOMEBREW_GITHUB_API_TOKEN")}",
      ]
  name "CAD3D"
  desc "3D modeller with Claude in a side panel"
  homepage "https://github.com/ottocmdmaster/CAD3D"

  depends_on macos: ">= :ventura"

  app "CAD3D.app"

  # appka je podepsaná jen ad-hoc (bez notarizace) – odstranění karantény, aby šla spustit bez „Otevřít přes pravé tlačítko“
  postflight do
    system_command "/usr/bin/xattr", args: ["-dr", "com.apple.quarantine", "#{appdir}/CAD3D.app"]
  end

  zap trash: ["~/.cad3d", "~/.cad3d_port"]
end
