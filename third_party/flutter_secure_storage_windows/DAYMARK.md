# Windows secure storage dependency

This is the implementation from [flutter_secure_storage_windows 4.2.2](https://pub.dev/packages/flutter_secure_storage_windows/versions/4.2.2). Its upstream license is in this directory. Daymark replaces the ATL string-conversion classes with Win32 conversions using the same thread code page. The credential storage and encryption code is upstream code. The local override lets the package build with the Windows desktop C++ workload without the optional ATL component.
