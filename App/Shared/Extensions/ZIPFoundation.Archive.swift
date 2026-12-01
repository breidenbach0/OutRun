//
// OutRun
// Copyright (C) 2026 Tim Fraedrich
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.
//
// This program is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
// GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License
// along with this program. If not, see https://www.gnu.org/licenses/.
//

import Foundation
import ZIPFoundation

enum ArchiveExtractionError: Error {
    /// The entry is (or inflates to) more than the allowed number of bytes.
    case entryTooLarge
}

extension Archive {

    /// Extracts an entry into memory, verifying its checksum.
    /// - parameter maximumSize: The maximum number of uncompressed bytes. Both the size declared in the archive and the
    ///   actual number of inflated bytes are checked, as the declared size of an untrusted archive cannot be relied on.
    /// - throws: `ArchiveExtractionError.entryTooLarge` if the entry exceeds `maximumSize`, or an `Archive.ArchiveError`
    ///   if the entry is corrupted.
    func extract(_ entry: Entry, maximumSize: UInt64) throws -> Data {
        guard entry.uncompressedSize <= maximumSize, let capacity = Int(exactly: entry.uncompressedSize) else {
            throw ArchiveExtractionError.entryTooLarge
        }
        var data = Data(capacity: capacity)
        _ = try extract(entry, skipCRC32: false) { chunk in
            guard UInt64(data.count) + UInt64(chunk.count) <= maximumSize else {
                throw ArchiveExtractionError.entryTooLarge
            }
            data.append(chunk)
        }
        return data
    }
}
