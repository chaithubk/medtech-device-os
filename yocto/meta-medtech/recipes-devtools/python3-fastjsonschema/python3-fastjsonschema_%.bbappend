# fastjsonschema only imports the standard-library urllib (urllib.parse at
# import time, urllib.request lazily for remote $ref). meta-python's recipe
# RDEPENDS on the third-party python3-urllib3, which pulls python3-pyopenssl
# -> python3-cryptography (Rust) and with it the whole Rust toolchain
# (rust-llvm-native ~105 min, rust-native ~52 min in run 48711876782).
RDEPENDS:${PN}:remove = "python3-urllib3"
RDEPENDS:${PN}:append = " python3-netclient"
