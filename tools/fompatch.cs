// fompatch: patches Fields of Mistria's assets.zip with the mod's scripts.
//
//   fompatch.exe patch   <original assets.zip> <output assets.zip> <mod folder>
//   fompatch.exe extract <assets.zip> <path inside zip> <output file>
//   fompatch.exe has     <assets.zip> <path inside zip>    (exit 0 = present, 3 = absent)
//
// assets.zip is a ZIP64 archive whose entries are all stored (uncompressed).
// Instead of rewriting 600+ MB, the patch keeps every original byte up to the
// central directory, appends the new or changed files after it, and writes a
// fresh central directory pointing changed entries at their new copies.
//
// <mod folder>\add\...   files added or replaced, at the same path inside the zip
// <mod folder>\edits.txt find/replace edits applied to files from the original zip

using System;
using System.Collections.Generic;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Text;

static class FomPatch
{
    // Where progress lines go: the console for fompatch.exe, the setup window for MistriaAccessSetup.
    public static Action<string> Log = Console.WriteLine;

    public static bool Has(string zip, string name)
    {
        return ReadArchive(zip).Entries.Any(x => x.Name == name);
    }

    class CdEntry
    {
        public byte[] Raw;          // whole central directory record
        public string Name;
        public uint LocalOffset;
        public ushort Method;
        public uint CompSize;
        public uint UncompSize;
    }

    class Archive
    {
        public List<CdEntry> Entries = new List<CdEntry>();
        public long CdOffset;
        public long CdSize;
    }

    static int Main(string[] args)
    {
        try
        {
            if (args.Length == 4 && args[0] == "patch") { Patch(args[1], args[2], args[3]); return 0; }
            if (args.Length == 3 && args[0] == "has")
            {
                return ReadArchive(args[1]).Entries.Any(x => x.Name == args[2]) ? 0 : 3;
            }
            if (args.Length == 4 && args[0] == "extract")
            {
                File.WriteAllBytes(args[3], ReadEntry(args[1], ReadArchive(args[1]), args[2]));
                return 0;
            }
            Console.Error.WriteLine("usage: fompatch patch <original zip> <output zip> <mod folder>");
            Console.Error.WriteLine("       fompatch extract <zip> <path in zip> <output file>");
            return 2;
        }
        catch (Exception e)
        {
            Console.Error.WriteLine("fompatch: " + e.Message);
            return 1;
        }
    }

    // ------------------------------------------------------------ reading

    static Archive ReadArchive(string path)
    {
        using (var fs = File.OpenRead(path))
        using (var br = new BinaryReader(fs))
        {
            long len = fs.Length;
            int tail = (int)Math.Min(len, 65557);
            fs.Seek(len - tail, SeekOrigin.Begin);
            byte[] buf = br.ReadBytes(tail);
            int eocd = -1;
            for (int i = buf.Length - 22; i >= 0; i--)
            {
                if (BitConverter.ToUInt32(buf, i) == 0x06054b50) { eocd = i; break; }
            }
            if (eocd < 0) throw new Exception(path + ": end of central directory not found");
            long eocdPos = len - tail + eocd;

            ulong total = BitConverter.ToUInt16(buf, eocd + 10);
            ulong cdSize = BitConverter.ToUInt32(buf, eocd + 12);
            ulong cdOff = BitConverter.ToUInt32(buf, eocd + 16);

            if (eocdPos >= 20)
            {
                fs.Seek(eocdPos - 20, SeekOrigin.Begin);
                if (br.ReadUInt32() == 0x07064b50)
                {
                    br.ReadUInt32();
                    long z64 = (long)br.ReadUInt64();
                    fs.Seek(z64, SeekOrigin.Begin);
                    if (br.ReadUInt32() != 0x06064b50) throw new Exception("bad ZIP64 end record");
                    br.ReadUInt64(); br.ReadUInt16(); br.ReadUInt16(); br.ReadUInt32(); br.ReadUInt32();
                    br.ReadUInt64();
                    total = br.ReadUInt64();
                    cdSize = br.ReadUInt64();
                    cdOff = br.ReadUInt64();
                }
            }

            var a = new Archive { CdOffset = (long)cdOff, CdSize = (long)cdSize };
            fs.Seek(a.CdOffset, SeekOrigin.Begin);
            byte[] cd = br.ReadBytes((int)cdSize);
            int p = 0;
            for (ulong n = 0; n < total; n++)
            {
                if (BitConverter.ToUInt32(cd, p) != 0x02014b50) throw new Exception("bad central directory record #" + n);
                int nameLen = BitConverter.ToUInt16(cd, p + 28);
                int extraLen = BitConverter.ToUInt16(cd, p + 30);
                int commentLen = BitConverter.ToUInt16(cd, p + 32);
                int recLen = 46 + nameLen + extraLen + commentLen;
                var e = new CdEntry();
                e.Raw = new byte[recLen];
                Buffer.BlockCopy(cd, p, e.Raw, 0, recLen);
                e.Method = BitConverter.ToUInt16(cd, p + 10);
                e.CompSize = BitConverter.ToUInt32(cd, p + 20);
                e.UncompSize = BitConverter.ToUInt32(cd, p + 24);
                e.LocalOffset = BitConverter.ToUInt32(cd, p + 42);
                e.Name = Encoding.UTF8.GetString(cd, p + 46, nameLen);
                a.Entries.Add(e);
                p += recLen;
            }
            return a;
        }
    }

    static byte[] ReadEntry(string path, Archive a, string name)
    {
        var matches = a.Entries.Where(x => x.Name == name).ToList();
        if (matches.Count == 0) throw new Exception(name + " is not in " + path);
        var e = matches[matches.Count - 1];
        if (e.Method != 0) throw new Exception(name + " is compressed (method " + e.Method + "); only stored entries are supported");
        if (e.CompSize == 0xFFFFFFFF || e.LocalOffset == 0xFFFFFFFF) throw new Exception(name + " needs ZIP64 sizes; not supported");
        using (var fs = File.OpenRead(path))
        using (var br = new BinaryReader(fs))
        {
            fs.Seek(e.LocalOffset, SeekOrigin.Begin);
            if (br.ReadUInt32() != 0x04034b50) throw new Exception("bad local header for " + name);
            fs.Seek(e.LocalOffset + 26, SeekOrigin.Begin);
            int nl = br.ReadUInt16();
            int xl = br.ReadUInt16();
            fs.Seek(e.LocalOffset + 30 + nl + xl, SeekOrigin.Begin);
            return br.ReadBytes((int)e.CompSize);
        }
    }

    // ------------------------------------------------------------ edits

    class Edit { public string File; public string Find; public string Replace; public int Line; }

    static List<Edit> ParseEdits(string path)
    {
        var edits = new List<Edit>();
        if (!File.Exists(path)) return edits;
        string[] lines = File.ReadAllText(path).Replace("\r\n", "\n").Split('\n');
        string file = null;
        Edit cur = null;
        StringBuilder sb = null;
        string section = null;
        for (int i = 0; i < lines.Length; i++)
        {
            string l = lines[i];
            if (l.StartsWith("@@file "))
            {
                file = l.Substring(7).Trim();
                continue;
            }
            if (l == "@@find")
            {
                if (file == null) throw new Exception("edits.txt line " + (i + 1) + ": @@find before @@file");
                cur = new Edit { File = file, Line = i + 1 };
                sb = new StringBuilder();
                section = "find";
                continue;
            }
            if (l == "@@replace")
            {
                if (cur == null || section != "find") throw new Exception("edits.txt line " + (i + 1) + ": @@replace without @@find");
                cur.Find = sb.ToString();
                sb = new StringBuilder();
                section = "replace";
                continue;
            }
            if (l == "@@end")
            {
                if (cur == null || section != "replace") throw new Exception("edits.txt line " + (i + 1) + ": @@end without @@replace");
                cur.Replace = sb.ToString();
                edits.Add(cur);
                cur = null;
                section = null;
                continue;
            }
            if (section != null)
            {
                sb.Append(l).Append('\n');
            }
        }
        if (section != null) throw new Exception("edits.txt: unfinished edit starting at line " + cur.Line);
        return edits;
    }

    static int CountOf(string hay, string needle)
    {
        int c = 0, i = 0;
        while ((i = hay.IndexOf(needle, i, StringComparison.Ordinal)) >= 0) { c++; i += needle.Length; }
        return c;
    }

    // ------------------------------------------------------------ writing

    static uint[] crcTable;
    static uint Crc32(byte[] data)
    {
        if (crcTable == null)
        {
            crcTable = new uint[256];
            for (uint i = 0; i < 256; i++)
            {
                uint c = i;
                for (int k = 0; k < 8; k++) c = (c & 1) != 0 ? 0xEDB88320u ^ (c >> 1) : c >> 1;
                crcTable[i] = c;
            }
        }
        uint crc = 0xFFFFFFFF;
        foreach (byte b in data) crc = crcTable[(crc ^ b) & 0xFF] ^ (crc >> 8);
        return crc ^ 0xFFFFFFFF;
    }

    public static void Patch(string original, string output, string modDir)
    {
        if (Path.GetFullPath(original).Equals(Path.GetFullPath(output), StringComparison.OrdinalIgnoreCase))
            throw new Exception("original and output must be different files");

        var a = ReadArchive(original);
        Log("Original: " + a.Entries.Count + " entries, central directory at " + a.CdOffset);
        if (a.Entries.Any(x => x.Name.StartsWith("assets/gml/scripts/Access/")))
            throw new Exception(original + " already contains the mod; point this at the untouched backup instead");

        // name -> new content
        var files = new SortedDictionary<string, byte[]>(StringComparer.Ordinal);

        string addDir = Path.Combine(modDir, "add");
        if (Directory.Exists(addDir))
        {
            foreach (var f in Directory.GetFiles(addDir, "*", SearchOption.AllDirectories))
            {
                string rel = f.Substring(addDir.Length).TrimStart('\\', '/').Replace('\\', '/');
                files[rel] = File.ReadAllBytes(f);
                Log("  add     " + rel);
            }
        }

        foreach (var group in ParseEdits(Path.Combine(modDir, "edits.txt")).GroupBy(x => x.File))
        {
            string text = Encoding.UTF8.GetString(ReadEntry(original, a, group.Key));
            bool crlf = text.Contains("\r\n");
            foreach (var ed in group)
            {
                string find = crlf ? ed.Find.Replace("\n", "\r\n") : ed.Find;
                string repl = crlf ? ed.Replace.Replace("\n", "\r\n") : ed.Replace;
                int n = CountOf(text, find);
                if (n != 1)
                    throw new Exception("edit at edits.txt line " + ed.Line + " (" + group.Key + "): find text appears " + n +
                        " times, expected once. The game has probably been updated; the edit needs redoing.");
                text = text.Replace(find, repl);
            }
            files[group.Key] = new UTF8Encoding(false).GetBytes(text);
            Log("  edit    " + group.Key + " (" + group.Count() + " edits)");
        }

        // Directory entries for added folders that the original doesn't have.
        var existing = new HashSet<string>(a.Entries.Select(x => x.Name), StringComparer.Ordinal);
        var dirs = new SortedSet<string>(StringComparer.Ordinal);
        foreach (var name in files.Keys)
        {
            int slash = name.LastIndexOf('/');
            while (slash > 0)
            {
                string d = name.Substring(0, slash + 1);
                if (!existing.Contains(d)) dirs.Add(d);
                slash = name.LastIndexOf('/', slash - 1);
            }
        }

        string tmp = output + ".tmp";
        if (File.Exists(tmp)) File.Delete(tmp);

        // 1. Every original byte before the central directory.
        using (var src = File.OpenRead(original))
        using (var dst = new FileStream(tmp, FileMode.CreateNew, FileAccess.Write))
        {
            byte[] buf = new byte[4 << 20];
            long left = a.CdOffset;
            while (left > 0)
            {
                int r = src.Read(buf, 0, (int)Math.Min(buf.Length, left));
                if (r <= 0) throw new Exception("unexpected end of " + original);
                dst.Write(buf, 0, r);
                left -= r;
            }
        }

        using (var fs = new FileStream(tmp, FileMode.Open, FileAccess.ReadWrite))
        using (var bw = new BinaryWriter(fs))
        {
            fs.Seek(0, SeekOrigin.End);
            ushort dosTime = 0, dosDate = (ushort)(((2026 - 1980) << 9) | (11 << 5) | 4);

            var newRecords = new Dictionary<string, byte[]>(StringComparer.Ordinal);

            Action<string, byte[], bool> writeLocal = (name, data, isDir) =>
            {
                byte[] nameBytes = Encoding.UTF8.GetBytes(name);
                uint crc = Crc32(data);
                long off = fs.Position;
                if (off > 0xFFFFFFFFL) throw new Exception("archive grew past 4 GB");
                bw.Write(0x04034b50u);
                bw.Write((ushort)20); bw.Write((ushort)0x0800); bw.Write((ushort)0);
                bw.Write(dosTime); bw.Write(dosDate);
                bw.Write(crc); bw.Write((uint)data.Length); bw.Write((uint)data.Length);
                bw.Write((ushort)nameBytes.Length); bw.Write((ushort)0);
                bw.Write(nameBytes);
                bw.Write(data);

                var ms = new MemoryStream();
                var cw = new BinaryWriter(ms);
                cw.Write(0x02014b50u);
                cw.Write((ushort)20); cw.Write((ushort)20); cw.Write((ushort)0x0800); cw.Write((ushort)0);
                cw.Write(dosTime); cw.Write(dosDate);
                cw.Write(crc); cw.Write((uint)data.Length); cw.Write((uint)data.Length);
                cw.Write((ushort)nameBytes.Length); cw.Write((ushort)0); cw.Write((ushort)0);
                cw.Write((ushort)0); cw.Write((ushort)0);
                cw.Write(isDir ? 0x10u : 0u);
                cw.Write((uint)off);
                cw.Write(nameBytes);
                cw.Flush();
                newRecords[name] = ms.ToArray();
            };

            foreach (var d in dirs) writeLocal(d, new byte[0], true);
            foreach (var kv in files) writeLocal(kv.Key, kv.Value, false);

            // 2. Central directory: original order, replaced entries swapped in, new ones at the end.
            long cdStart = fs.Position;
            long count = 0;
            var used = new HashSet<string>(StringComparer.Ordinal);
            foreach (var e in a.Entries)
            {
                byte[] rec;
                if (newRecords.TryGetValue(e.Name, out rec) && used.Add(e.Name)) bw.Write(rec);
                else bw.Write(e.Raw);
                count++;
            }
            foreach (var kv in newRecords)
            {
                if (used.Contains(kv.Key) || existing.Contains(kv.Key)) continue;
                bw.Write(kv.Value);
                count++;
            }
            long cdEnd = fs.Position;
            long cdLen = cdEnd - cdStart;

            // 3. ZIP64 end record, locator, classic end record.
            long z64 = fs.Position;
            bw.Write(0x06064b50u);
            bw.Write((ulong)44);
            bw.Write((ushort)45); bw.Write((ushort)45);
            bw.Write(0u); bw.Write(0u);
            bw.Write((ulong)count); bw.Write((ulong)count);
            bw.Write((ulong)cdLen); bw.Write((ulong)cdStart);

            bw.Write(0x07064b50u);
            bw.Write(0u); bw.Write((ulong)z64); bw.Write(1u);

            bw.Write(0x06054b50u);
            bw.Write((ushort)0); bw.Write((ushort)0);
            bw.Write(count >= 0xFFFF ? (ushort)0xFFFF : (ushort)count);
            bw.Write(count >= 0xFFFF ? (ushort)0xFFFF : (ushort)count);
            bw.Write(cdLen >= 0xFFFFFFFFL ? 0xFFFFFFFFu : (uint)cdLen);
            bw.Write(cdStart >= 0xFFFFFFFFL ? 0xFFFFFFFFu : (uint)cdStart);
            bw.Write((ushort)0);
            Log("Patched: " + count + " entries");
        }

        // 4. Check the result with .NET's own zip reader before swapping it in.
        using (var z = ZipFile.OpenRead(tmp))
        {
            foreach (var kv in files)
            {
                var entry = z.GetEntry(kv.Key);
                if (entry == null) throw new Exception("verify: " + kv.Key + " missing from patched zip");
                using (var s = entry.Open())
                using (var ms = new MemoryStream())
                {
                    s.CopyTo(ms);
                    if (!ms.ToArray().SequenceEqual(kv.Value)) throw new Exception("verify: " + kv.Key + " content differs");
                }
            }
            if (z.Entries.Count != a.Entries.Count + files.Keys.Count(k => !existing.Contains(k)) + dirs.Count)
                throw new Exception("verify: unexpected entry count " + z.Entries.Count);
        }
        Log("Verified with System.IO.Compression");

        if (File.Exists(output)) File.Delete(output);
        File.Move(tmp, output);
    }
}
