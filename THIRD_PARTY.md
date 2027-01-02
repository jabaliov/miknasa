# Third-party software

Miknasa itself is under the [MIT license](LICENSE) and contains no third-party code. It starts Mole and Czkawka as separate programs, and includes a list made from Homebrew Cask data.

| Project | Version | Use |
| --- | --- | --- |
| [Mole](https://github.com/tw93/Mole/tree/V1.78.0) | 1.78.0 tested, newer 1.x accepted | Separate command-line tool, GPL-3.0. Downloaded from its own release page or used from Homebrew. Not included or modified. |
| [Czkawka](https://github.com/qarmin/czkawka/releases/tag/12.0.2) | 12.0.2 tested, newer 12.x accepted | Separate command-line tool, MIT. Downloaded from its own release page on request. Not included or modified. |
| [Homebrew Cask](https://github.com/Homebrew/homebrew-cask) | Data of 2027-01-01 | BSD-2-Clause. Scripts/casks.json is a shortened list of where apps keep their files, made by Scripts/Casks.swift. Included in the app. |
| [Sparkle](https://github.com/sparkle-project/Sparkle/releases/tag/2.11.2) | 2.11.2 | MIT, with the notices in its LICENSE file. Installs updates of the app. Included in the app, without its XPC services. |
| macOS system frameworks | platform provided | SwiftUI, AppKit, Foundation, CryptoKit and system symbols. |

No third-party binaries are in Miknasa.zip. Engine pins live in EngineUpdates.swift and Scripts/check-sparkle.sh. Miknasa is independent of the above projects. Their authors do not endorse it.

## Homebrew Cask license

```
BSD 2-Clause License

Copyright (c) 2013-present, Homebrew contributors
All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are met:

* Redistributions of source code must retain the above copyright notice, this
  list of conditions and the following disclaimer.

* Redistributions in binary form must reproduce the above copyright notice,
  this list of conditions and the following disclaimer in the documentation
  and/or other materials provided with the distribution.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS"
AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE
FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL
DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR
SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER
CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY,
OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```
