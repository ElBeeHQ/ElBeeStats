# Sparkle setup (one time)

ElBee Stats updates itself with [Sparkle](https://sparkle-project.org), as ElBee Player does. Every update is signed
with an EdDSA key only you hold; the app refuses anything that doesn't match the public half in
`GitHubDownloadStats-Info.plist`. ElBee Stats has its own key, kept in the keychain under the Sparkle account
`ElBeeStats`, separate from ElBee Player's.

1. Resolve the package so Sparkle's tools exist locally:

   ```bash
   xcodebuild -resolvePackageDependencies -project GitHubDownloadStats.xcodeproj -scheme GitHubDownloadStats -derivedDataPath build/DerivedData
   ```

2. Generate the key pair. The private key goes into your login keychain; the public key is printed:

   ```bash
   ./build/DerivedData/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_keys --account ElBeeStats
   ```

3. Paste the printed public key into `GitHubDownloadStats-Info.plist` as the value of `SUPublicEDKey`.

4. Back the private key up somewhere safe (lose it and installed copies can never be updated again):

   ```bash
   ./build/DerivedData/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_keys --account ElBeeStats -x ~/Desktop/elbeestats-sparkle-private-key
   ```

   Keep that file out of the repository and delete it from the Desktop once it is stored safely.

5. Release as usual (`Scripts/publish-release.sh vX.Y.Z`): the script signs the zip, checks the key matches the app's,
   and adds the release to `appcast.xml` on the public repository.
