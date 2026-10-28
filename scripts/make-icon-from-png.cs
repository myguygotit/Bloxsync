using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;

class MakeIcoFromPng
{
    static void Main()
    {
        string pngPath = Path.Combine("assets", "logo.png");
        if (!File.Exists(pngPath))
        {
            Console.WriteLine("assets/logo.png not found!");
            return;
        }

        using (Bitmap src = new Bitmap(pngPath))
        using (Bitmap bmp = new Bitmap(64, 64, PixelFormat.Format32bppArgb))
        using (Graphics g = Graphics.FromImage(bmp))
        {
            g.SmoothingMode = SmoothingMode.HighQuality;
            g.InterpolationMode = InterpolationMode.HighQualityBicubic;
            g.PixelOffsetMode = PixelOffsetMode.HighQuality;
            g.Clear(Color.Transparent);
            g.DrawImage(src, new Rectangle(0, 0, 64, 64));

            IntPtr hIcon = bmp.GetHicon();
            using (Icon icon = Icon.FromHandle(hIcon))
            using (FileStream fs = new FileStream("bloxsync.ico", FileMode.Create))
            {
                icon.Save(fs);
            }
        }
        Console.WriteLine("bloxsync.ico created successfully from assets/logo.png!");
    }
}
