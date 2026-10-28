using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.IO;

class IconGen
{
    static void Main()
    {
        using (Bitmap bmp = new Bitmap(64, 64))
        using (Graphics g = Graphics.FromImage(bmp))
        {
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.Clear(Color.Transparent);

            // Modern rounded rectangle with cyan to royal blue gradient
            Rectangle rect = new Rectangle(2, 2, 60, 60);
            using (GraphicsPath path = new GraphicsPath())
            {
                int radius = 14;
                path.AddArc(rect.X, rect.Y, radius, radius, 180, 90);
                path.AddArc(rect.Right - radius, rect.Y, radius, radius, 270, 90);
                path.AddArc(rect.Right - radius, rect.Bottom - radius, radius, radius, 0, 90);
                path.AddArc(rect.X, rect.Bottom - radius, radius, radius, 90, 90);
                path.CloseFigure();

                using (LinearGradientBrush brush = new LinearGradientBrush(rect, Color.FromArgb(37, 99, 235), Color.FromArgb(14, 165, 233), 45f))
                {
                    g.FillPath(brush, path);
                }
                using (Pen borderPen = new Pen(Color.FromArgb(96, 165, 250), 1.5f))
                {
                    g.DrawPath(borderPen, path);
                }
            }

            // Lightning Bolt symbol (white with crisp angles)
            PointF[] bolt = new PointF[]
            {
                new PointF(35f, 13f),
                new PointF(21f, 34f),
                new PointF(32f, 34f),
                new PointF(27f, 51f),
                new PointF(44f, 29f),
                new PointF(33f, 29f)
            };
            g.FillPolygon(Brushes.White, bolt);

            IntPtr hIcon = bmp.GetHicon();
            using (Icon icon = Icon.FromHandle(hIcon))
            using (FileStream fs = new FileStream("bloxsync.ico", FileMode.Create))
            {
                icon.Save(fs);
            }
        }
        Console.WriteLine("bloxsync.ico generated successfully!");
    }
}
