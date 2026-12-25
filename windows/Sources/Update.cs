using System;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Net;
using System.Security.Cryptography;
using System.Text;

namespace MiniJosh
{
    /// Fetches new versions from Josh's GitHub. Nothing is installed until you click "Update now".
    /// These run on a background thread.
    static class Updater
    {
        const string Home = "https://raw.githubusercontent.com/JOSH-MOTION/MiniJosh/main/";

        static byte[] Get(string name)
        {
            ServicePointManager.SecurityProtocol |= (SecurityProtocolType)3072;      // TLS 1.2
            using (var w = new WebClient()) { w.Headers["Cache-Control"] = "no-cache"; return w.DownloadData(Home + name); }
        }

        /// null means it couldn't check.
        public static Release Check()
        {
            try { return Release.Parse(Encoding.UTF8.GetString(Get("version.txt"))); } catch (Exception) { return null; }
        }

        /// A small zip reader, so no extra Windows library is needed. Reads the list at the end of the zip.
        public static void Unzip(byte[] z, string folder)
        {
            string root = Path.GetFullPath(folder) + Path.DirectorySeparatorChar;
            int end = z.Length - 22;
            while (BitConverter.ToUInt32(z, end) != 0x06054b50) end--;
            int count = BitConverter.ToUInt16(z, end + 10), at = (int)BitConverter.ToUInt32(z, end + 16);
            for (int n = 0; n < count; n++)
            {
                int method = BitConverter.ToUInt16(z, at + 10), packed = (int)BitConverter.ToUInt32(z, at + 20);
                int nameLength = BitConverter.ToUInt16(z, at + 28), extra = BitConverter.ToUInt16(z, at + 30), comment = BitConverter.ToUInt16(z, at + 32);
                int local = (int)BitConverter.ToUInt32(z, at + 42);
                string name = Encoding.UTF8.GetString(z, at + 46, nameLength);
                at += 46 + nameLength + extra + comment;
                string file = Path.GetFullPath(Path.Combine(folder, name.Replace('/', Path.DirectorySeparatorChar)));
                if (!file.StartsWith(root, StringComparison.OrdinalIgnoreCase)) throw new InvalidDataException(name);
                if (name.EndsWith("/")) { Directory.CreateDirectory(file); continue; }
                Directory.CreateDirectory(Path.GetDirectoryName(file));
                int start = local + 30 + BitConverter.ToUInt16(z, local + 26) + BitConverter.ToUInt16(z, local + 28);
                using (var from = new MemoryStream(z, start, packed))
                using (var to = File.Create(file))
                {
                    if (method == 0) from.CopyTo(to);
                    else using (var d = new DeflateStream(from, CompressionMode.Decompress)) d.CopyTo(to);
                }
            }
        }

        /// Downloads, checks the fingerprint, builds and swaps the program. Returns null when all went well.
        public static string Install(Release r)
        {
            string folder = Path.Combine(Path.GetTempPath(), "MiniJosh-" + Guid.NewGuid().ToString("N"));
            try
            {
                byte[] data;
                try { data = Get("downloads/Mini-Josh-Windows.zip"); } catch (WebException) { return "I couldn't download it. Check the internet and try again."; }
                string print;
                using (var sha = SHA256.Create()) print = BitConverter.ToString(sha.ComputeHash(data)).Replace("-", "").ToLowerInvariant();
                if (print != r.Hash) return "The new version isn't ready yet. I'll try again later.";

                Directory.CreateDirectory(folder);
                Unzip(data, folder);
                string place = Path.Combine(folder, "Mini Josh Windows");
                // "/update" makes the installer leave restarting to us.
                var i = new ProcessStartInfo("cmd.exe", "/c install.bat /update") { WorkingDirectory = place, UseShellExecute = false, CreateNoWindow = true };
                using (var p = Process.Start(i))
                {
                    if (!p.WaitForExit(180000)) return "The update is taking too long, so I stopped waiting. Try again later.";
                    if (p.ExitCode == 0) return null;
                }
                return "The update didn't work, so I'm still the old me. Nothing is lost.";
            }
            catch (Exception) { return "The update didn't work, so I'm still the old me. Nothing is lost."; }
            finally { try { Directory.Delete(folder, true); } catch (Exception) { } }
        }
    }
}
