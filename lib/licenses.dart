// The licenses shown in Settings → About → Licenses, next to the ones Flutter adds itself:
// Foyer Home's own (MIT), the font's (OFL), the QR scanner's (Apache 2.0) and the photo credits.
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const kRepoUrl = 'github.com/arcnorth-ca/foyer-home';

/// Who took the scenery photos.
const kPhotoCredits = 'Photos from Unsplash, including ones by Christian Joudrey, John Fowler and Jonny Gios';

const _mit = '''MIT License

Copyright (c) 2026 matthewsleclair-hue (Foyer TV, Foyer Home)

Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.''';

bool _added = false;

/// Adds Foyer Home's licenses to the ones Flutter lists (once).
void addLicenses() {
  if (_added) return;
  _added = true;
  LicenseRegistry.addLicense(() async* {
    yield const LicenseEntryWithLineBreaks(['Foyer Home'], _mit);
    yield LicenseEntryWithLineBreaks(['Plus Jakarta Sans'], await rootBundle.loadString('fonts/OFL.txt'));
    yield LicenseEntryWithLineBreaks(['ZXing Android Embedded'],
        'Copyright (C) 2012-2022 ZXing authors, Journey Mobile\n\n${await rootBundle.loadString('licenses/Apache-2.0.txt')}');
    yield const LicenseEntryWithLineBreaks(['Scenery photos'], '$kPhotoCredits. Used under the Unsplash License (unsplash.com/license).');
  });
}
