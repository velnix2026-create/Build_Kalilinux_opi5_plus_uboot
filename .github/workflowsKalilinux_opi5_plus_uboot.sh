name: Build Kali U-Boot ARM64 Image

on:
  workflow_dispatch:

jobs:
  build-image:
    runs-on: ubuntu-24.04
    steps:
      - name: Checkout Repository
        uses: actions/checkout@v4

      - name: Free Disk Space on Runner
        run: |
          sudo rm -rf /usr/share/dotnet /opt/ghc /usr/local/share/boost /usr/local/lib/android /opt/hostedtoolcache/CodeQL
          sudo docker image prune --all --force || true
          df -h

      - name: Build Kali U-Boot Image
        run: |
          chmod +x build_kali_opi5plus.sh
          sudo bash ./build_kali_opi5plus.sh

      - name: Upload Build Artifact
        uses: actions/upload-artifact@v4
        with:
          name: Kali-OrangePi5Plus-UBOOT-Build
          path: /opt/build_image_opi5plus/Kali-OrangePi5Plus-RK3588-1.0-KALI-FULL-HW-UBOOT.img.zst
          retention-days: 5
