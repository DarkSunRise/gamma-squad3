using System;
using System.IO;
using System.Net;
using System.Windows.Forms;

internal static class Program
{
    [STAThread]
    static int Main(string[] args)
    {
        ServicePointManager.SecurityProtocol = SecurityProtocolType.Tls12;
        bool install = args.Length == 2 || args.Length == 4;
        install = install && args[0] == "--install";
        try {
            if (install) {
                if (args.Length == 4 && args[2] != "--gamma") return 2;
                var utf8 = new System.Text.UTF8Encoding(false);
                Console.SetOut(new StreamWriter(Console.OpenStandardOutput(), utf8) { AutoFlush = true });
                Console.SetError(new StreamWriter(Console.OpenStandardError(), utf8) { AutoFlush = true });
                Backend.Install(args[1], args.Length == 4 ? args[3] : "", Console.WriteLine);
                return 0;
            }
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            string root = args.Length == 2 && (args[0] == "--root" || args[0] == "--upgrade") ? args[1] : "";
            using (var form = new MainForm(root)) {
                form.AutoInstall = args.Length == 2 && args[0] == "--upgrade" && Backend.Upgradeable(root);
                Application.Run(form);
            }
            return 0;
        } catch (Exception e) {
            if (install) Console.Error.WriteLine(e);
            else MessageBox.Show(e.Message, "Squad3", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }
}
