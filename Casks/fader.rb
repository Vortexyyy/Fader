cask "fader" do
  version "1.0.0"
  sha256 :no_check

  url "https://github.com/Vortexyyy/Fader/releases/download/v#{version}/Fader-v#{version}.dmg"
  name "Fader"
  desc "Native macOS menu-bar per-app volume mixer with EQ, VU meters, and audio routing"
  homepage "https://github.com/Vortexyyy/Fader"

  depends_on macos: ">= :sequoia"

  app "Fader.app"
end
