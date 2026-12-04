# eisencode-install · binaries v2.4.7 (xz parts)
Branch carrying eisencode v2.4.7 fork binaries as xz parts, each < 100MB,
so the codeload archive of this branch works as an install fallback on
networks where the GitHub release-assets CDN is blocked.
Reassemble: cat x64.part-00 x64.part-01 | xz -d > eisencode && chmod +x eisencode
