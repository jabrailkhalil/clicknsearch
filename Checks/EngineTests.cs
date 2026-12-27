using System;
using System.Collections;
using System.Collections.Generic;
using System.Reflection;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;

// Exercise the compiled application. These tests never open a volume or a USN journal.
public static class EngineTests {
    const BindingFlags Instance = BindingFlags.Instance | BindingFlags.NonPublic | BindingFlags.Public;
    const BindingFlags Static = BindingFlags.Static | BindingFlags.NonPublic | BindingFlags.Public;

    public static void Run(string file) {
        var app = Assembly.LoadFrom(file);
        CheckWildcards(app);
        CheckUpdateSequence(app);
        CheckJournalCursor(app);
    }

    static void CheckWildcards(Assembly app) {
        var indexType = app.GetType("Clicknwin.FindIndex", true);
        var scanType = app.GetType("Clicknwin.SpaceScan", true);
        var folderType = app.GetType("Clicknwin.SpaceFolder", true);
        var fileType = app.GetType("Clicknwin.SpaceFile", true);
        var token = CancellationToken.None;
        var scan = scanType.GetConstructors(Instance)[0].Invoke(new object[] { @"C:\", token, null });
        var root = scanType.GetField("Root", Instance).GetValue(scan);
        var field = folderType.GetField("Leaves", Instance);
        var makeFile = fileType.GetConstructors(Instance)[0];
        var files = (IList)Activator.CreateInstance(field.FieldType);
        field.SetValue(root, files);

        const int fileCount = 1800;
        var random = new Random(1506);
        var extensions = new[] { "dat", "png", "log", "txt", "docx", "dll", "json", "mp4", "cache", "tmp", "xml", "cs", "bmp" };
        const string letters = "abcDEFxyz_-12345строкаЗаМеНа模板";
        var names = new List<string>();
        for (int i = 0; i < fileCount; i++) {
            int length = 2 + random.Next(24);
            var chars = new StringBuilder();
            for (int k = 0; k < length; k++) chars.Append(letters[random.Next(letters.Length)]);
            chars.Append(i).Append(".").Append(extensions[random.Next(extensions.Length)]);
            string name = chars.ToString();
            names.Add(name);
            files.Add(makeFile.Invoke(new object[] { name, 10L, 10L, 0L, 0L }));
        }
        folderType.GetField("Files", Instance).SetValue(root, (long)fileCount);
        var indexes = Array.CreateInstance(indexType, 1);
        var build = indexType.GetConstructor(Instance, null, new[] { scanType, typeof(CancellationToken) }, null);
        var search = indexType.GetMethod("Search", Static);
        var count = search.ReturnType.GetField("Total", Instance);
        var rows = search.ReturnType.GetField("Results", Instance);
        const int cases = 320;
        using (var index = (IDisposable)build.Invoke(new object[] { scan, token })) {
            indexes.SetValue(index, 0);
            for (int i = 0; i < cases; i++) {
                string original = names[random.Next(fileCount)];
                var pattern = new StringBuilder();
                int from = random.Next(original.Length);
                if (from != 0) pattern.Append('*');
                for (int j = from; j < original.Length; j++) {
                    int choice = random.Next(7);
                    pattern.Append(choice == 0 ? '*' : choice == 1 ? '?' :
                        choice == 2 ? Char.ToUpperInvariant(original[j]) : original[j]);
                }
                if (pattern.ToString().IndexOfAny(new[] { '*', '?' }) < 0) pattern.Append('*');
                string q = i == 0 ? "*" : pattern.ToString();
                string regexText = "^" + Regex.Escape(q).Replace("\\*", ".*").Replace("\\?", ".") + "$";
                var regex = new Regex(regexText, RegexOptions.CultureInvariant | RegexOptions.IgnoreCase, TimeSpan.FromSeconds(1));
                var expected = names.FindAll(x => regex.IsMatch(x));
                var got = search.Invoke(null, new object[] { indexes, q, 0, token });
                var actual = (long)count.GetValue(got);
                var results = (IList)rows.GetValue(got);
                if (actual != expected.Count || results.Count != Math.Min(200, actual))
                    throw new Exception(q + " expected " + expected.Count + " matches, got " + actual);
                var seen = new HashSet<string>();
                foreach (var item in results) {
                    string name = (string)item.GetType().GetField("Name", Instance).GetValue(item);
                    if (!regex.IsMatch(name) || !seen.Add(name)) throw new Exception("Invalid result " + q + " -> " + name);
                }
            }
        }
        Console.WriteLine("PASS {0} wildcard comparisons on {1} generated names", cases, names.Count);
    }

    static void CheckUpdateSequence(Assembly app) {
        var restore = app.GetType("Clicknwin.SpaceScan+MftReader", true).GetMethod("Restore", Static);
        foreach (int stride in new[] { 1024, 4096 }) {
            int sectors = stride / 512;
            byte[] pristine = new byte[stride];
            pristine[4] = 48;
            pristine[6] = (byte)(sectors + 1);
            pristine[20] = 80;
            pristine[48] = 0xAC;
            pristine[49] = 0xFE;
            for (int i = 1; i <= sectors; i++) {
                pristine[48 + 2 * i] = (byte)i;
                pristine[49 + 2 * i] = (byte)(i + 1);
                pristine[i * 512 - 2] = 0xAC;
                pristine[i * 512 - 1] = 0xFE;
            }
            var test = (byte[])pristine.Clone();
            if (!(bool)restore.Invoke(null, new object[] { test, 0, stride })) throw new Exception("Valid NTFS sequence rejected.");
            for (int i = 1; i <= sectors; i++) {
                if (test[i * 512 - 2] != i || test[i * 512 - 1] != i + 1) throw new Exception("Incorrect NTFS sequence.");
            }
            test = (byte[])pristine.Clone();
            test[stride - 1] = 0;
            if ((bool)restore.Invoke(null, new object[] { test, 0, stride })) throw new Exception("Torn NTFS record accepted.");
            test = (byte[])pristine.Clone();
            test[4] = 1;
            if ((bool)restore.Invoke(null, new object[] { test, 0, stride })) throw new Exception("Corrupt NTFS offset accepted.");
        }
        Console.WriteLine("PASS synthetic 1 KiB and 4 KiB MFT update sequences, torn records and invalid offsets");
    }

    static void CheckJournalCursor(Assembly app) {
        var type = app.GetType("Clicknwin.NtfsVolume+Cursor", true);
        object cursor = Activator.CreateInstance(type);
        type.GetField("Serial", Instance).SetValue(cursor, 1L);
        type.GetField("Journal", Instance).SetValue(cursor, 2L);
        type.GetField("Next", Instance).SetValue(cursor, 3L);
        var accept = type.GetMethod("Accept", Instance);
        Func<long,long,long,long,bool> valid = (serial, journal, first, next) =>
            (bool)accept.Invoke(cursor, new object[] { serial, journal, first, next });
        if (!valid(1,2,3,3) || !valid(1,2,1,7) || valid(2,2,1,7) || valid(1,3,1,7) || valid(1,2,4,7) || valid(1,2,1,2))
            throw new Exception("Incorrect USN cursor validity.");
        Console.WriteLine("PASS 6 synthetic USN cursor checks");
    }
}
