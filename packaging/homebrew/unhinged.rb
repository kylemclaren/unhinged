# The Homebrew cask, kept here as the source for Casks/unhinged.rb in
# kylemclaren/homebrew-tap. After a release, set version and sha256 from the release
# workflow's summary (or SHA256SUMS.txt) and commit it to the tap.
cask "unhinged" do
  version "0.1.0"
  sha256 "adbaccf6fe551840e405357864bf8e22238a32b0b27525380353fa6ec0c761be"

  url "https://github.com/kylemclaren/unhinged/releases/download/v#{version}/Unhinged-#{version}.dmg",
      verified: "github.com/kylemclaren/unhinged/"
  name "Unhinged"
  desc "Hands your coding agent's session to a cloud sandbox when you close your MacBook's lid"
  homepage "https://unhinged.dev"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: ">= :sonoma"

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
