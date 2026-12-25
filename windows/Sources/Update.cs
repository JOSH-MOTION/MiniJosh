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
        /// The second is a mirror of the same GitHub files, for when GitHub says "too many requests".
        public static string[] Homes = { "https://raw.githubusercontent.com/JOSH-MOTION/MiniJosh/main/", "https://cdn.jsdelivr.net/gh/JOSH-MOTION/MiniJosh@main/" };

        /// Tries each home until one gives an answer that passes "good". null when none does.
        static byte[] Get(string name, Func<byte[], bool> good)
        {
            ServicePointManager.SecurityProtocol |= (SecurityProtocolType)3072;      // TLS 1.2
            foreach (string home in Homes)
                try
                {
                    using (var w = new WebClient())
                    {
                        w.Headers["Cache-Control"] = "no-cache";
                        byte[] d = w.DownloadData(home + name);
                        if (good(d)) return d;
                    }
                }
                catch (WebException) { }
            return null;
        }

        /// null means it couldn't check.
        public static Release Check()
        {
            try
            {
                Release r = null;
                Get("version.txt", d => (r = Release.Parse(Encoding.UTF8.GetString(d))) != null);
                return r;
            }
            catch (Exception) { return null; }
        }

        static string Print(byte[] data)
        {
            using (var sha = SHA256.Create()) return BitConverter.ToString(sha.ComputeHash(data)).Replace("-", "").ToLowerInvariant();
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
                // Only a file with the exact fingerprint from version.txt is accepted.
                byte[] data = Get("downloads/Mini-Josh-Windows-" + r.Version + ".zip", d => Print(d) == r.Hash);
                if (data == null) return "I couldn't get the new version now. Check the internet, or try again later.";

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
