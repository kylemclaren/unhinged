# The Homebrew cask, kept here as the source for Casks/unhinged.rb in
# kylemclaren/homebrew-tap. After a release, set version and sha256 from the release
# workflow's summary (or SHA256SUMS.txt) and commit it to the tap.
cask "unhinged" do
  version "0.1.1"
  sha256 "81761c8ba6037487faa0fbd863b59ba9add6bd40d3ebbde23a2ed2c00b2f5c9a"

  url "https://github.com/kylemclaren/unhinged/releases/download/v#{version}/Unhinged-#{version}.dmg"
  name "Unhinged"
  desc "Moves your coding agent's session to a cloud sandbox when the lid closes"
  homepage "https://unhinged.fly.dev/"

  livecheck do
    url :url
    strategy :github_latest
  end

  auto_updates true
  depends_on macos: :sonoma

  app "Unhinged.app"

  zap trash: [
    "~/.unhinged",
    "~/Library/Preferences/dev.unhinged.app.plist",
  ]

  caveats do
    <<~EOS
      Until Unhinged is notarised, Gatekeeper refuses to open it on first launch.
      After installing, clear the quarantine flag:

        xattr -dr com.apple.quarantine #{appdir}/Unhinged.app

      Unhinged reads the MacBook lid's hinge angle. Set up Sprites first: log in with
      the sprite CLI, then check that `ssh ORG@sprites.dev sprite list` works.
    EOS
  end
end
