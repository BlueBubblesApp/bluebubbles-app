import 'dart:ffi';
import 'dart:io';

const Set<Abi> _android64BitAbis = <Abi>{
  Abi.androidArm64,
  Abi.androidX64,
  Abi.androidRiscv64,
};

bool is64BitAndroidAbi(Abi abi) => _android64BitAbis.contains(abi);

bool get is64BitAndroid => Platform.isAndroid && is64BitAndroidAbi(Abi.current());
