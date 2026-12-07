// Index of media used in Premiere projects, for "Find in Prem projects".
// Reads .prproj files (gzipped XML) read-only, never writes to them.
using System;
using System.Collections.Generic;
using System.IO;
using System.IO.Compression;
using System.Text;
using System.Xml;

public class PremIndex
{
    public class Entry { public string Path; public bool Proxy; public string Bins; }
    public class Proj { public string Rel; public long Ticks; public long Size; public List<Entry> Media = new List<Entry>(); }

    public string Root;
    public Dictionary<string, Proj> Projects = new Dictionary<string, Proj>(StringComparer.OrdinalIgnoreCase);
    public int Removed;

    // Auto-saves and Atom checkpoints are copies, not projects.
    public static bool Excluded(string rel)
    {
        string r = "\\" + rel.ToLowerInvariant();
        return r.Contains("\\adobe premiere pro auto-save\\") || r.Contains("auto-save\\")
            || r.Contains("\\checkpoints\\") || r.Contains("_atom-premiere_checkpoints\\");
    }

    public static PremIndex Load(string indexFile, string root)
    {
        var ix = new PremIndex();
        ix.Root = root.TrimEnd('\\');
        if (!File.Exists(indexFile)) return ix;
        Proj cur = null;
        foreach (string line in File.ReadLines(indexFile, Encoding.UTF8))
        {
            string[] f = line.Split('\t');
            if (f[0] == "P" && f.Length >= 4)
            {
                cur = new Proj { Rel = f[1], Ticks = long.Parse(f[2]), Size = long.Parse(f[3]) };
                ix.Projects[cur.Rel] = cur;
            }
            else if (f[0] == "M" && f.Length >= 4 && cur != null)
            {
                cur.Media.Add(new Entry { Path = f[1], Proxy = f[2] == "1", Bins = f[3] });
            }
        }
        return ix;
    }

    public void Save(string indexFile)
    {
        string tmp = indexFile + ".tmp";
        using (var w = new StreamWriter(tmp, false, new UTF8Encoding(false)))
        {
            foreach (var p in Projects.Values)
            {
                w.Write("P\t"); w.Write(p.Rel); w.Write('\t'); w.Write(p.Ticks); w.Write('\t'); w.Write(p.Size); w.Write('\n');
                foreach (var m in p.Media)
                {
                    w.Write("M\t"); w.Write(m.Path); w.Write(m.Proxy ? "\t1\t" : "\t0\t"); w.Write(m.Bins); w.Write('\n');
                }
            }
        }
        if (File.Exists(indexFile)) File.Delete(indexFile);
        File.Move(tmp, indexFile);
    }

    static IEnumerable<string> SafeEnum(string dir)
    {
        var stack = new Stack<string>();
        stack.Push(dir);
        while (stack.Count > 0)
        {
            string d = stack.Pop();
            string[] files = new string[0], subs = new string[0];
            try { files = Directory.GetFiles(d, "*.prproj"); } catch { }
            try { subs = Directory.GetDirectories(d); } catch { }
            foreach (string f in files) yield return f;
            foreach (string s in subs)
            {
                string n = Path.GetFileName(s).ToLowerInvariant();
                if (n.Contains("auto-save") || n == "checkpoints" || n == "_atom-premiere_checkpoints") continue;
                stack.Push(s);
            }
        }
    }

    // Drops projects no longer on disk; returns the ones that are new or changed.
    public List<string> Diff()
    {
        var onDisk = new Dictionary<string, FileInfo>(StringComparer.OrdinalIgnoreCase);
        foreach (string full in SafeEnum(Root))
        {
            string rel = full.Substring(Root.Length + 1);
            if (Excluded(rel)) continue;
            onDisk[rel] = new FileInfo(full);
        }
        var gone = new List<string>();
        foreach (string rel in Projects.Keys) if (!onDisk.ContainsKey(rel)) gone.Add(rel);
        foreach (string rel in gone) Projects.Remove(rel);
        Removed = gone.Count;
        var stale = new List<string>();
        foreach (var kv in onDisk)
        {
            Proj p;
            if (!Projects.TryGetValue(kv.Key, out p) || p.Ticks != kv.Value.LastWriteTimeUtc.Ticks || p.Size != kv.Value.Length)
                stale.Add(kv.Key);
        }
        return stale;
    }

    // Re-reads one project. Throws on an unreadable file (it stays stale and is retried next run).
    public void Rescan(string rel)
    {
        string full = Path.Combine(Root, rel);
        var fi = new FileInfo(full);
        var p = new Proj { Rel = rel, Ticks = fi.LastWriteTimeUtc.Ticks, Size = fi.Length };
        p.Media = Scan(full);
        Projects[rel] = p;
    }

    class Obj { public string Type; public string Name; public string FilePath; public List<KeyValuePair<string, string>> Refs = new List<KeyValuePair<string, string>>(); }

    static readonly HashSet<string> Types = new HashSet<string> {
        "Media", "VideoMediaSource", "AudioMediaSource", "VideoClip", "AudioClip",
        "MasterClip", "ClipProjectItem", "BinProjectItem", "RootProjectItem" };
    static readonly HashSet<string> RefNames = new HashSet<string> { "Item", "MasterClip", "Clip", "Source", "Media", "ProxyMedia" };

    public static List<Entry> Scan(string file)
    {
        var objs = new Dictionary<string, Obj>();
        using (var fs = new FileStream(file, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
        {
            int b1 = fs.ReadByte(), b2 = fs.ReadByte();
            fs.Position = 0;
            Stream s = (b1 == 0x1F && b2 == 0x8B) ? (Stream)new GZipStream(fs, CompressionMode.Decompress) : fs;
            var settings = new XmlReaderSettings { DtdProcessing = DtdProcessing.Ignore, IgnoreWhitespace = true, IgnoreComments = true, CheckCharacters = false };
            using (var r = XmlReader.Create(new CleanReader(s), settings))
            {
                Obj cur = null;
                bool skipRead = false;
                while (skipRead || r.Read())
                {
                    skipRead = false;
                    if (r.NodeType != XmlNodeType.Element) continue;
                    int d = r.Depth;
                    string ln = r.LocalName;
                    if (d <= 1)
                    {
                        cur = null;
                        if (d == 1 && Types.Contains(ln))
                        {
                            string id = r.GetAttribute("ObjectUID") ?? r.GetAttribute("ObjectID");
                            if (id != null) { cur = new Obj { Type = ln }; objs[id] = cur; }
                        }
                        continue;
                    }
                    if (cur == null) continue;
                    if (RefNames.Contains(ln))
                    {
                        string v = r.GetAttribute("ObjectURef") ?? r.GetAttribute("ObjectRef");
                        if (v != null) cur.Refs.Add(new KeyValuePair<string, string>(ln, v));
                    }
                    if (ln == "Name" && d == 3 && cur.Name == null && cur.Type.EndsWith("ProjectItem") && !r.IsEmptyElement)
                    {
                        cur.Name = r.ReadElementContentAsString(); skipRead = true;
                    }
                    else if (cur.Type == "Media" && d == 2 && (ln == "ActualMediaFilePath" || (ln == "FilePath" && cur.FilePath == null)) && !r.IsEmptyElement)
                    {
                        string v = r.ReadElementContentAsString(); skipRead = true;
                        if (v.Length > 0) cur.FilePath = v;
                    }
                }
            }
        }

        // Proxy media: referenced as ProxyMedia from a media source.
        var proxies = new HashSet<string>();
        foreach (var o in objs.Values)
            if (o.Type.EndsWith("MediaSource"))
                foreach (var rf in o.Refs) if (rf.Key == "ProxyMedia") proxies.Add(rf.Value);

        // Bins: walk from the root bin down to each clip, then clip -> master clip -> clips -> sources -> media.
        var bins = new Dictionary<string, List<string>>();
        var seen = new HashSet<string>();
        foreach (var kv in objs)
            if (kv.Value.Type == "RootProjectItem") WalkBin(objs, kv.Key, "", seen, bins);

        var result = new List<Entry>();
        var byPath = new Dictionary<string, Entry>(StringComparer.OrdinalIgnoreCase);
        foreach (var kv in objs)
        {
            var o = kv.Value;
            // Skip synthetic media (titles, bars etc. have a bare number, not a path).
            if (o.Type != "Media" || o.FilePath == null || (o.FilePath.IndexOf('\\') < 0 && o.FilePath.IndexOf('/') < 0)) continue;
            List<string> bl;
            bins.TryGetValue(kv.Key, out bl);
            Entry e;
            if (!byPath.TryGetValue(o.FilePath, out e))
            {
                e = new Entry { Path = o.FilePath, Proxy = proxies.Contains(kv.Key), Bins = "" };
                byPath[o.FilePath] = e; result.Add(e);
            }
            if (bl != null)
                foreach (string b in bl)
                    if (("|" + e.Bins + "|").IndexOf("|" + b + "|", StringComparison.OrdinalIgnoreCase) < 0)
                        e.Bins = e.Bins.Length == 0 ? b : e.Bins + "|" + b;
        }
        return result;
    }

    // Some projects carry stray control characters (e.g. 0x02 in marker text) that XmlReader rejects.
    class CleanReader : StreamReader
    {
        public CleanReader(Stream s) : base(s, Encoding.UTF8, true, 65536) { }
        public override int Read(char[] buffer, int index, int count)
        {
            int n = base.Read(buffer, index, count);
            for (int i = index; i < index + n; i++)
            {
                char c = buffer[i];
                if (c < 0x20 && c != '\t' && c != '\n' && c != '\r') buffer[i] = ' ';
            }
            return n;
        }
    }

    static void WalkBin(Dictionary<string, Obj> objs, string binId, string path, HashSet<string> seen, Dictionary<string, List<string>> bins)
    {
        Obj b;
        if (!objs.TryGetValue(binId, out b) || !seen.Add(binId)) return;
        foreach (var rf in b.Refs)
        {
            if (rf.Key != "Item") continue;
            Obj it;
            if (!objs.TryGetValue(rf.Value, out it)) continue;
            if (it.Type == "BinProjectItem")
                WalkBin(objs, rf.Value, path.Length == 0 ? (it.Name ?? "?") : path + "/" + (it.Name ?? "?"), seen, bins);
            else if (it.Type == "ClipProjectItem")
                foreach (string mid in MediaOf(objs, it))
                {
                    List<string> l;
                    if (!bins.TryGetValue(mid, out l)) { l = new List<string>(); bins[mid] = l; }
                    string label = path.Length == 0 ? "(top level)" : path;
                    if (!l.Contains(label)) l.Add(label);
                }
        }
    }

    static IEnumerable<string> MediaOf(Dictionary<string, Obj> objs, Obj clipItem)
    {
        foreach (string mc in RefsOf(objs, clipItem, "MasterClip"))
            foreach (string c in RefsOf(objs, objs[mc], "Clip"))
                foreach (string src in RefsOf(objs, objs[c], "Source"))
                {
                    var so = objs[src];
                    foreach (var rf in so.Refs)
                        if ((rf.Key == "Media" || rf.Key == "ProxyMedia") && objs.ContainsKey(rf.Value))
                            yield return rf.Value;
                }
    }

    static IEnumerable<string> RefsOf(Dictionary<string, Obj> objs, Obj o, string key)
    {
        foreach (var rf in o.Refs)
            if (rf.Key == key && objs.ContainsKey(rf.Value)) yield return rf.Value;
    }

    // Rows: file name searched, project rel path, bins, match kind, path as linked in the project.
    public List<string[]> Find(string[] files, string scope)
    {
        var rows = new List<string[]>();
        string sc = (scope ?? "").TrimEnd('\\');
        bool scopeIsFile = sc.EndsWith(".prproj", StringComparison.OrdinalIgnoreCase);
        foreach (string f in files)
        {
            string name = Path.GetFileName(f);
            foreach (var p in Projects.Values)
            {
                if (sc.Length > 0)
                {
                    if (scopeIsFile ? !p.Rel.Equals(sc, StringComparison.OrdinalIgnoreCase)
                                    : !p.Rel.StartsWith(sc + "\\", StringComparison.OrdinalIgnoreCase)) continue;
                }
                foreach (var m in p.Media)
                {
                    if (!string.Equals(Path.GetFileName(m.Path), name, StringComparison.OrdinalIgnoreCase)) continue;
                    bool exact = string.Equals(m.Path, f, StringComparison.OrdinalIgnoreCase);
                    string kind = (m.Proxy ? "Proxy, " : "") + (exact ? "this file" : "same name, other path");
                    rows.Add(new string[] { name, p.Rel, m.Bins.Length == 0 ? "(no bin)" : m.Bins.Replace("|", "; "), kind, m.Path });
                }
            }
        }
        return rows;
    }

    public int CountInScope(string scope)
    {
        string sc = (scope ?? "").TrimEnd('\\');
        if (sc.Length == 0) return Projects.Count;
        if (sc.EndsWith(".prproj", StringComparison.OrdinalIgnoreCase)) return Projects.ContainsKey(sc) ? 1 : 0;
        int n = 0;
        foreach (string rel in Projects.Keys) if (rel.StartsWith(sc + "\\", StringComparison.OrdinalIgnoreCase)) n++;
        return n;
    }
}
