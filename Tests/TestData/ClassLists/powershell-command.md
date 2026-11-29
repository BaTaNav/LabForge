Used this powershell command to make the test CSV files.


```bash
$dir = '.\Tests\TestData\ClassLists'
New-Item -ItemType Directory -Path $dir -Force | Out-Null
Set-Content "$dir\valid.csv"           "StudentId,Name`nr0123456,Jan Peeters`nr0234567,Sara Janssens`nr0345678,Ali Yilmaz"
Set-Content "$dir\valid-semicolon.csv" "StudentId;Name`nr0123456;Jan Peeters`nr0234567;Sara Janssens"
Set-Content "$dir\empty-rows.csv"      "StudentId,Name`nr0123456,Jan Peeters`n,`nr0234567,Sara Janssens"
Set-Content "$dir\duplicate-id.csv"    "StudentId,Name`nr0123456,Jan Peeters`nr0123456,Jan Kopie"
Set-Content "$dir\duplicate-name.csv"  "StudentId,Name`nr0123456,Jan Peeters`nr0234567,Jan Peeters"
Set-Content "$dir\invalid-chars.csv"   "StudentId,Name`nr0123456,Jan Peeters`nr0 234/567,Sara Janssens"
Set-Content "$dir\missing-column.csv"  "Id,Naam`nr0123456,Jan Peeters"
```