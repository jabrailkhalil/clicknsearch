# Source and component notices

## Click’n’Search and Click’n’Win

[Click’n’Search](https://github.com/jabrailkhalil/clicknsearch) is maintained by [jabrailkhalil](https://github.com/jabrailkhalil). The search engine, WPF interface, translation resources and search artwork originate in the same author’s [Click’n’Win](https://github.com/jabrailkhalil/clicknwin) project. The integrated version is built from [its standalone search entry point](https://github.com/jabrailkhalil/clicknwin/tree/main/Source/Standalone).

The [source list](Source/Sources.psd1) identifies the shared modules. [The sync script](Tools/Sync-FromClickNWin.ps1) also imports the theme, icon and the relevant subset of the translation dictionaries. The screenshots in `docs` show the WPF interface with synthetic test files.

The author has not specified a general reuse license for these sources and assets in this snapshot. Public access to the code does not itself grant a license to redistribute it. Contact the author for permission to reuse or distribute it beyond any rights already granted.

## Windows and .NET Framework

The build references the .NET Framework, WPF and Windows metadata available on the build machine. The program uses Windows Shell, Windows Runtime and Win32 interfaces, including the taskbar and local file system APIs. Segoe fonts and icon glyphs are resolved from Windows at runtime.

Microsoft supplies these platform components under their own terms. This repository does not redistribute their binaries, font files, the compiler or Windows SDK metadata. Application icons shown by Windows belong to the respective applications. The project includes no external application packages or third-party runtime libraries.
