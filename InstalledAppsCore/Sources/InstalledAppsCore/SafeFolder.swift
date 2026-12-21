//
//  SafeFolder.swift
//  Vallum
//
//  Walks another app's folders by file descriptor. The app owns these folders and
//  can be running, so it could swap any of them for a link at any moment. Every step
//  opens the next item relative to its parent with O_NOFOLLOW, so the kernel refuses
//  links and no path is resolved again after it was checked.
//

import Foundation

enum SafeFolder {
	/// A descriptor for the folder at relative under root, opened one folder at a time
	/// without following links. nil if any part is missing, not a folder or a link.
	static func open(_ root: URL, _ relative: String) -> Int32? {
		var current = Darwin.open(root.path, O_RDONLY | O_DIRECTORY)
		guard current >= 0 else { return nil }
		for part in relative.split(separator: "/") {
			let next = openat(current, String(part), O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
			close(current)
			guard next >= 0 else { return nil }
			current = next
		}
		return current
	}

	/// The names in an open folder, without "." and ".."
	static func names(in folder: Int32) -> [String] {
		let copy = dup(folder)
		guard copy >= 0, let directory = fdopendir(copy) else {
			if copy >= 0 { close(copy) }
			return []
		}
		defer { closedir(directory) }
		var names: [String] = []
		while let entry = readdir(directory) {
			let name = withUnsafePointer(to: &entry.pointee.d_name) { pointer in
				pointer.withMemoryRebound(to: CChar.self, capacity: Int(entry.pointee.d_namlen) + 1) { String(cString: $0) }
			}
			if name != "." && name != ".." {
				names.append(name)
			}
		}
		return names
	}

	/// The type bits of an item in an open folder, without following a link
	static func type(of name: String, in folder: Int32) -> mode_t? {
		var info = stat()
		guard fstatat(folder, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else { return nil }
		return info.st_mode & S_IFMT
	}

	/// Removes everything inside an open folder. Links are removed as links, folders are
	/// emptied through their own descriptors and then removed.
	static func removeContents(of folder: Int32) throws {
		for name in names(in: folder) {
			if type(of: name, in: folder) == S_IFDIR {
				let child = openat(folder, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
				if child >= 0 {
					defer { close(child) }
					try removeContents(of: child)
					if unlinkat(folder, name, AT_REMOVEDIR) != 0 {
						throw AppDataActionError.failed(path: name, reason: String(cString: strerror(errno)))
					}
					continue
				}
				// Swapped for a link since it was checked, so remove it as one below
			}
			if unlinkat(folder, name, 0) != 0 && errno != ENOENT {
				throw AppDataActionError.failed(path: name, reason: String(cString: strerror(errno)))
			}
		}
	}

	/// Calls visit for every folder and regular file under an open folder, depth first,
	/// with paths relative to it. Files are handed over already open, and links are skipped.
	static func walk(_ folder: Int32, prefix: String = "", visit: (_ relative: String, _ file: FileHandle?, _ size: Int64) throws -> Void) throws {
		for name in names(in: folder) {
			let relative = prefix.isEmpty ? name : prefix + "/" + name
			switch type(of: name, in: folder) {
			case S_IFDIR?:
				let child = openat(folder, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
				guard child >= 0 else { continue }
				defer { close(child) }
				try visit(relative, nil, 0)
				try walk(child, prefix: relative, visit: visit)
			case S_IFREG?:
				let descriptor = openat(folder, name, O_RDONLY | O_NOFOLLOW)
				guard descriptor >= 0 else { continue }
				var info = stat()
				guard fstat(descriptor, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else {
					close(descriptor)
					continue
				}
				let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
				try visit(relative, handle, Int64(info.st_size))
			default:
				// Links, gone files and anything else are skipped
				continue
			}
		}
	}
}
