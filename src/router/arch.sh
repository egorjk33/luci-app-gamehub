# Map the OpenWrt package ABI. uname alone cannot tell the endianness of MIPS.
archpair(){
    case "$1" in
      aarch64|aarch64_*|arm64) echo 'aarch64 arm64';;
      arm_cortex-a5*|arm_cortex-a7*|arm_cortex-a8*|arm_cortex-a9*|arm_cortex-a15*|arm_v7*|armv7*|arm_armv7*) echo 'armv7 arm';;
      arm1176*|arm_arm1176*|arm_v6*|armv6*|arm_mpcore*) echo 'armv6 arm';;
      x86_64|amd64) echo 'x86_64 x86_64';;
      i386_pentium4) echo 'i386_pentium4 x86';;
      mipsel|mipsel_*) echo 'mipsel mipsel';;
      mips|mips_*) echo 'mips mips';;
      riscv64|riscv64_*) echo 'riscv64 riscv64';;
      *) return 1;;
    esac
}
