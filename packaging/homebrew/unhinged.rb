# The Homebrew cask, kept here as the source for Casks/unhinged.rb in
# kylemclaren/homebrew-tap. After a release, set version and sha256 from the release
# workflow's summary (or SHA256SUMS.txt) and commit it to the tap.
cask "unhinged" do
  version "0.1.2"
  sha256 "f93e9931d61f6187e31ca86c110f87dfc8bfb84daa312ef664d656a48452f53c"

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
