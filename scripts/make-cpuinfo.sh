#!/bin/bash
# Erzeugt eine Fake-/proc/cpuinfo für Cowrie:
# 2 Sockel x 64 Kerne = 128 CPUs (AMD EPYC 9554)
#
# Verwendung (als User cowrie im Cowrie-Ordner):
#   bash scripts/make-cpuinfo.sh > honeyfs/proc/cpuinfo

FLAGS="fpu vme de pse tsc msr pae mce cx8 apic sep mtrr pge mca cmov pat pse36 clflush mmx fxsr sse sse2 ht syscall nx mmxext pdpe1gb rdtscp lm constant_tsc rep_good nopl cpuid pni pclmulqdq ssse3 fma cx16 sse4_1 sse4_2 x2apic movbe popcnt aes xsave avx f16c rdrand hypervisor lahf_lm abm sse4a topoext ibpb stibp fsgsbase bmi1 avx2 smep bmi2 erms avx512f avx512dq rdseed adx smap clflushopt clwb avx512cd sha_ni avx512bw avx512vl xsaveopt arat avx512vbmi umip vaes vpclmulqdq avx512_vnni rdpid"

for i in $(seq 0 127); do
  printf 'processor\t: %d\n' "$i"
  printf 'vendor_id\t: AuthenticAMD\ncpu family\t: 25\nmodel\t\t: 17\n'
  printf 'model name\t: AMD EPYC 9554 64-Core Processor\n'
  printf 'stepping\t: 1\ncpu MHz\t\t: 3100.000\ncache size\t: 1024 KB\n'
  printf 'physical id\t: %d\nsiblings\t: 64\n' "$((i / 64))"
  printf 'core id\t\t: %d\ncpu cores\t: 64\n' "$((i % 64))"
  printf 'apicid\t\t: %d\nfpu\t\t: yes\nflags\t\t: %s\n' "$i" "$FLAGS"
  printf 'bogomips\t: 6200.00\naddress sizes\t: 52 bits physical, 57 bits virtual\n\n'
done
