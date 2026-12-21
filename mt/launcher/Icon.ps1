# Make a multi-resolution Windows icon for the same radar shown in MainForm.
function New-SquadIcon([string]$Path) {
    Add-Type -AssemblyName System.Drawing
    $sizes=16,24,32,48,64,128,256
    $bytes=[Collections.Generic.List[byte[]]]::new()
    foreach ($sz in $sizes) {
        $bmp=[Drawing.Bitmap]::new($sz,$sz)
        $g=[Drawing.Graphics]::FromImage($bmp)
        $g.SmoothingMode='AntiAlias'
        $g.ScaleTransform(($sz/64.0),($sz/64.0))
        $lime=[Drawing.SolidBrush]::new([Drawing.Color]::FromArgb(183,230,134))
        $ink=[Drawing.SolidBrush]::new([Drawing.Color]::FromArgb(16,23,24))
        $ring=[Drawing.Pen]::new([Drawing.Color]::FromArgb(93,133,126),3.0)
        $beam=[Drawing.Pen]::new($lime,4.0)
        $g.FillEllipse($ink,0,0,64,64)
        $g.DrawEllipse($ring,4,4,56,56)
        $g.DrawEllipse($ring,15,15,34,34)
        $g.DrawArc($beam,4,4,56,56,-82,112)
        $g.DrawLine($beam,32,32,52,13)
        $g.FillEllipse($lime,27,27,10,10)
        $g.FillEllipse($lime,11,15,7,7)
        $g.FillEllipse($lime,37,43,7,7)
        $stream=[IO.MemoryStream]::new()
        $bmp.Save($stream,[Drawing.Imaging.ImageFormat]::Png)
        $bytes.Add($stream.ToArray())
        foreach ($o in $stream,$beam,$ring,$lime,$ink,$g,$bmp) { $o.Dispose() }
    }
    $w=[IO.BinaryWriter]::new([IO.File]::Create($Path))
    try {
        $w.Write([uint16]0); $w.Write([uint16]1); $w.Write([uint16]$sizes.Count)
        $offset=6+16*$sizes.Count
        for ($i=0;$i -lt $sizes.Count;$i++) {
            $s=[byte]($sizes[$i]%256)
            $w.Write([byte[]]@($s,$s,0,0,1,0,32,0))
            $w.Write([int]$bytes[$i].Length); $w.Write([int]$offset)
            $offset+=$bytes[$i].Length
        }
        foreach ($b in $bytes) {$w.Write($b)}
    } finally { $w.Dispose() }
}
