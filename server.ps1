param(
	[ValidateRange(1024, 65535)]
	[int]$Port = 8765,
	[switch]$SetupAdmin,
	[string]$AdminEmail = "gyuui3030@gmail.com"
)

$ErrorActionPreference = "Stop"
$script:Root = [System.IO.Path]::GetFullPath($PSScriptRoot)
$script:AdminEmail = if ([string]::IsNullOrWhiteSpace($env:NEXTSTEP_ADMIN_EMAIL)) { $AdminEmail.Trim() } else { $env:NEXTSTEP_ADMIN_EMAIL.Trim() }
$script:PublicUrl = if ([string]::IsNullOrWhiteSpace($env:NEXTSTEP_PUBLIC_URL)) { "http://127.0.0.1:$Port" } else { $env:NEXTSTEP_PUBLIC_URL.TrimEnd("/") }
$script:DatabaseDirectory = Join-Path $env:LOCALAPPDATA "NEXTSTEP"
$script:DatabasePath = Join-Path $script:DatabaseDirectory "records.sqlite"
$script:Categories = @(
	@{ id = "agri"; name = "เกษตรและแปรรูป"; color = "#2878e5" },
	@{ id = "retail"; name = "ค้าปลีกและบริการ"; color = "#52b788" },
	@{ id = "trade"; name = "ช่างและก่อสร้าง"; color = "#f4a261" },
	@{ id = "transport"; name = "ขนส่งและโลจิสติกส์"; color = "#8b6bd6" },
	@{ id = "office"; name = "สำนักงานและธุรการ"; color = "#e76f91" },
	@{ id = "health"; name = "สุขภาพและการศึกษา"; color = "#36a3b8" }
)
$script:CategoryIds = @($script:Categories | ForEach-Object { $_.id })
$script:StaticPages = @("index.html", "companies.html", "profile.html", "my-profile.html", "DBTL.html", "Promax.html", "past 1.html", "past 2.html", "past 3.html", "past4.html", "past5.html", "admin-login.html", "reset-password.html", "theme.css")
$script:AllowedOrigins = @(
	"http://127.0.0.1:$Port",
	"http://localhost:$Port",
	"http://127.0.0.1:3000",
	"http://localhost:3000"
)

function New-DatabaseConnection {
	return New-SQLiteConnection -DataSource $script:DatabasePath
}

function Initialize-Database {
	[void](New-Item -ItemType Directory -Path $script:DatabaseDirectory -Force)
	$connection = New-DatabaseConnection
	try {
		$command = $connection.CreateCommand()
		try {
			$command.CommandText = @"
CREATE TABLE IF NOT EXISTS employer_submissions (
	id INTEGER PRIMARY KEY AUTOINCREMENT,
	company_name TEXT NOT NULL,
	contact_name TEXT NOT NULL,
	email TEXT NOT NULL,
	phone TEXT NOT NULL DEFAULT '',
	job_title TEXT NOT NULL,
	category_id TEXT NOT NULL,
	location TEXT NOT NULL,
	salary TEXT NOT NULL DEFAULT '',
	description TEXT NOT NULL,
	created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE TABLE IF NOT EXISTS candidate_interests (
	id INTEGER PRIMARY KEY AUTOINCREMENT,
	candidate_name TEXT NOT NULL,
	email TEXT NOT NULL,
	phone TEXT NOT NULL DEFAULT '',
	category_id TEXT NOT NULL,
	job_title TEXT NOT NULL,
	location TEXT NOT NULL DEFAULT '',
	note TEXT NOT NULL DEFAULT '',
	created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE INDEX IF NOT EXISTS idx_employer_category ON employer_submissions(category_id);
CREATE INDEX IF NOT EXISTS idx_interest_category ON candidate_interests(category_id);
CREATE TABLE IF NOT EXISTS user_accounts (
	id INTEGER PRIMARY KEY AUTOINCREMENT,
	full_name TEXT NOT NULL,
	email TEXT NOT NULL COLLATE NOCASE UNIQUE,
	password_salt TEXT NOT NULL,
	password_hash TEXT NOT NULL,
	created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE TABLE IF NOT EXISTS auth_sessions (
	token_hash TEXT PRIMARY KEY,
	user_id INTEGER NOT NULL REFERENCES user_accounts(id) ON DELETE CASCADE,
	expires_at INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS password_reset_tokens (
	user_id INTEGER PRIMARY KEY REFERENCES user_accounts(id) ON DELETE CASCADE,
	token_hash TEXT NOT NULL UNIQUE,
	expires_at INTEGER NOT NULL,
	requested_at INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS user_profiles (
	user_id INTEGER PRIMARY KEY REFERENCES user_accounts(id) ON DELETE CASCADE,
	nickname TEXT NOT NULL DEFAULT '',
	phone TEXT NOT NULL DEFAULT '',
	avatar_data TEXT NOT NULL DEFAULT '',
	updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE TABLE IF NOT EXISTS user_documents (
	id INTEGER PRIMARY KEY AUTOINCREMENT,
	user_id INTEGER NOT NULL REFERENCES user_accounts(id) ON DELETE CASCADE,
	file_name TEXT NOT NULL,
	content_type TEXT NOT NULL,
	file_size INTEGER NOT NULL,
	file_data TEXT NOT NULL,
	created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE TABLE IF NOT EXISTS job_catalog (
	job_id TEXT PRIMARY KEY,
	source TEXT NOT NULL,
	company_name TEXT NOT NULL,
	job_title TEXT NOT NULL,
	location TEXT NOT NULL DEFAULT '',
	salary TEXT NOT NULL DEFAULT ''
);
CREATE TABLE IF NOT EXISTS job_document_requirements (
	job_id TEXT PRIMARY KEY REFERENCES job_catalog(job_id) ON DELETE CASCADE,
	requirements_json TEXT NOT NULL DEFAULT '[]',
	updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE TABLE IF NOT EXISTS candidate_job_records (
	id INTEGER PRIMARY KEY AUTOINCREMENT,
	user_id INTEGER NOT NULL REFERENCES user_accounts(id) ON DELETE CASCADE,
	job_id TEXT NOT NULL REFERENCES job_catalog(job_id),
	record_type TEXT NOT NULL CHECK(record_type IN ('interest', 'application')),
	status TEXT NOT NULL,
	document_ids_json TEXT NOT NULL DEFAULT '[]',
	created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
	updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
	UNIQUE(user_id, job_id, record_type)
);
CREATE TABLE IF NOT EXISTS contact_submissions (
	id INTEGER PRIMARY KEY AUTOINCREMENT,
	name TEXT NOT NULL,
	email TEXT NOT NULL DEFAULT '',
	phone TEXT NOT NULL DEFAULT '',
	message TEXT NOT NULL,
	status TEXT NOT NULL DEFAULT 'new' CHECK(status IN ('new', 'reviewing', 'replied', 'closed')),
	created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
	updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE INDEX IF NOT EXISTS idx_user_documents_user ON user_documents(user_id);
CREATE INDEX IF NOT EXISTS idx_auth_session_expiry ON auth_sessions(expires_at);
CREATE INDEX IF NOT EXISTS idx_password_reset_expiry ON password_reset_tokens(expires_at);
CREATE INDEX IF NOT EXISTS idx_candidate_job_records_user ON candidate_job_records(user_id, record_type);
CREATE INDEX IF NOT EXISTS idx_candidate_job_records_status ON candidate_job_records(status);
CREATE INDEX IF NOT EXISTS idx_contact_submissions_status ON contact_submissions(status, created_at);
INSERT OR IGNORE INTO job_catalog (job_id, source, company_name, job_title, location, salary) VALUES
('nb01', 'index', 'กลุ่มแปรรูปผลผลิตชุมชน', 'เจ้าหน้าที่ควบคุมคุณภาพผลผลิต', 'อำเภอศรีบุญเรือง', 'ตามประสบการณ์'),
('nb02', 'index', 'ศูนย์รวบรวมสินค้าเกษตร', 'พนักงานคัดบรรจุผลผลิต', 'อำเภอนากลาง', 'รายวัน'),
('nb03', 'index', 'ร้านค้าปลีกในชุมชน', 'พนักงานขายหน้าร้าน', 'อำเภอเมืองหนองบัวลำภู', 'ตามตกลง'),
('nb04', 'index', 'ธุรกิจบริการในพื้นที่', 'พนักงานบริการลูกค้า', 'อำเภอโนนสัง', 'ตามชั่วโมงทำงาน'),
('nb05', 'index', 'ทีมช่างและซ่อมบำรุง', 'ช่างไฟฟ้าประจำอาคาร', 'อำเภอเมืองหนองบัวลำภู', 'ตามประสบการณ์'),
('nb06', 'index', 'ผู้รับเหมางานก่อสร้างในพื้นที่', 'ผู้ช่วยช่างก่อสร้าง', 'อำเภอนาวัง', 'รายวัน ตามตกลง'),
('nb07', 'index', 'ผู้ให้บริการขนส่งท้องถิ่น', 'พนักงานขับรถส่งสินค้า', 'อำเภอเมืองหนองบัวลำภู', 'ตามตกลงและรอบงาน'),
('nb08', 'index', 'ศูนย์กระจายสินค้าในจังหวัด', 'พนักงานคลังสินค้า', 'อำเภอศรีบุญเรือง', 'ตามรอบกะ'),
('nb09', 'index', 'สำนักงานธุรกิจท้องถิ่น', 'เจ้าหน้าที่ธุรการ', 'อำเภอเมืองหนองบัวลำภู', 'ตามประสบการณ์'),
('nb10', 'index', 'สำนักงานบัญชีในพื้นที่', 'ผู้ช่วยบัญชี', 'อำเภอสุวรรณคูหา', 'ตามตกลง'),
('nb11', 'index', 'คลินิกชุมชน', 'เจ้าหน้าที่ประสานงานคลินิก', 'อำเภอเมืองหนองบัวลำภู', 'ตามตกลง'),
('nb12', 'index', 'ศูนย์การเรียนรู้ชุมชน', 'ผู้ช่วยงานการศึกษา', 'อำเภอนากลาง', 'ตามชั่วโมงทำงาน'),
('nb13', 'index', 'ร้านอาหารชุมชน', 'ผู้ช่วยจัดเตรียมอาหาร', 'อำเภอเมืองหนองบัวลำภู', 'ประมาณ 7,500–9,000 บาท/เดือน (ประมาณการ)'),
('nb14', 'index', 'กลุ่มเกษตรชุมชน', 'พนักงานช่วยคัดแยกผลผลิต', 'อำเภอนากลาง', 'ประมาณ 8,000–9,500 บาท/เดือน (ประมาณการ)'),
('nb15', 'index', 'ศูนย์บริการชุมชน', 'ผู้ช่วยดูแลความสะอาดสถานที่', 'อำเภอศรีบุญเรือง', 'ประมาณ 8,500–9,800 บาท/เดือน (ประมาณการ)'),
('j1', 'companies', 'Northstar Digital', 'Senior Frontend Developer', 'อาคารสาทรสแควร์ เขตสาทร กรุงเทพฯ', '65,000–90,000 บาท'),
('j2', 'companies', 'Form & Function', 'Product Designer', 'ทำงานทางไกล · เขตวัฒนา กรุงเทพฯ', '50,000–75,000 บาท'),
('j3', 'companies', 'Goodday Studio', 'Digital Marketing Specialist', 'อำเภอเมืองเชียงใหม่', '35,000–48,000 บาท'),
('j4', 'companies', 'Vertex Partners', 'Business Analyst', 'เขตคลองเตย กรุงเทพฯ', '45,000–60,000 บาท'),
('j5', 'companies', 'Cloudpath Technology', 'Backend Engineer', 'เขตพระโขนง กรุงเทพฯ', '60,000–85,000 บาท');
"@
			[void]$command.ExecuteNonQuery()
		}
		finally {
			$command.Dispose()
		}
	}
	finally {
		$connection.Close()
		$connection.Dispose()
	}
}

function Invoke-DatabaseCommand {
	param(
		[Parameter(Mandatory = $true)][string]$Query,
		[hashtable]$Parameters = @{},
		[switch]$Scalar,
		[switch]$Rows
	)

	$connection = New-DatabaseConnection
	try {
		$command = $connection.CreateCommand()
		try {
			$command.CommandText = $Query
			foreach ($key in $Parameters.Keys) {
				$value = $Parameters[$key]
				if ($null -eq $value) {
					$value = [DBNull]::Value
				}
				[void]$command.Parameters.AddWithValue("@$key", $value)
			}
			if ($Scalar) {
				return $command.ExecuteScalar()
			}
			if ($Rows) {
				$reader = $command.ExecuteReader()
				try {
					$result = @()
					while ($reader.Read()) {
						$row = [ordered]@{}
						for ($index = 0; $index -lt $reader.FieldCount; $index++) {
							$row[$reader.GetName($index)] = $reader.GetValue($index)
						}
						$result += [pscustomobject]$row
					}
					return ,$result
				}
				finally {
					$reader.Close()
					$reader.Dispose()
				}
			}
			return $command.ExecuteNonQuery()
		}
		finally {
			$command.Dispose()
		}
	}
	finally {
		$connection.Close()
		$connection.Dispose()
	}
}

function Write-HttpResponse {
	param(
		[Parameter(Mandatory = $true)]$Response,
		[Parameter(Mandatory = $true)][int]$StatusCode,
		[Parameter(Mandatory = $true)][string]$ContentType,
		[byte[]]$Body = [byte[]]@()
	)

	$Response.StatusCode = $StatusCode
	$Response.ContentType = $ContentType
	$Response.ContentEncoding = [System.Text.Encoding]::UTF8
	$Response.ContentLength64 = $Body.Length
	$Response.Headers["X-Content-Type-Options"] = "nosniff"
	$Response.Headers["Cache-Control"] = "no-store"
	if ($Body.Length -gt 0) {
		$Response.OutputStream.Write($Body, 0, $Body.Length)
	}
	$Response.Close()
}

function Write-JsonResponse {
	param($Response, [int]$StatusCode, $Value)

	if ($Value -is [System.Array]) {
		$json = ConvertTo-Json $Value -Depth 6 -Compress
	}
	else {
		$json = ConvertTo-Json -InputObject $Value -Depth 6 -Compress
	}
	$body = [System.Text.Encoding]::UTF8.GetBytes($json)
	Write-HttpResponse -Response $Response -StatusCode $StatusCode -ContentType "application/json; charset=utf-8" -Body $body
}

function Read-JsonBody {
	param($Request, [int64]$MaxBytes = 32768)

	if ($Request.ContentLength64 -lt 1 -or $Request.ContentLength64 -gt $MaxBytes) {
		throw [System.ArgumentException]::new("คำขอมีขนาดไม่ถูกต้อง")
	}
	if ($Request.ContentType -notmatch "^application/json(?:\s*;|$)") {
		throw [System.ArgumentException]::new("ต้องส่งข้อมูลในรูปแบบ JSON")
	}
	$reader = New-Object System.IO.StreamReader($Request.InputStream, [System.Text.Encoding]::UTF8)
	try {
		$text = $reader.ReadToEnd()
		try {
			return ConvertFrom-Json -InputObject $text -ErrorAction Stop
		}
		catch {
			throw [System.ArgumentException]::new("รูปแบบ JSON ไม่ถูกต้อง")
		}
	}
	finally {
		$reader.Dispose()
	}
}

function Get-FieldValue {
	param(
		[Parameter(Mandatory = $true)]$Data,
		[Parameter(Mandatory = $true)][string]$Name,
		[Parameter(Mandatory = $true)][string]$Label,
		[Parameter(Mandatory = $true)][int]$MaxLength,
		[switch]$Optional
	)

	$property = $Data.PSObject.Properties[$Name]
	$value = if ($null -ne $property) { ([string]$property.Value).Trim() } else { "" }
	if (-not $Optional -and [string]::IsNullOrWhiteSpace($value)) {
		throw [System.ArgumentException]::new("กรุณากรอก$Label")
	}
	if ($value.Length -gt $MaxLength) {
		throw [System.ArgumentException]::new("$Labelยาวเกินกำหนด")
	}
	return $value
}

function Assert-Category {
	param([string]$CategoryId)

	if ($script:CategoryIds -notcontains $CategoryId) {
		throw [System.ArgumentException]::new("กรุณาเลือกหมวดหมู่งานที่ถูกต้อง")
	}
}

function Assert-Email {
	param([string]$Email)

	if ($Email.Length -gt 254 -or $Email -notmatch "^[^@\s]+@[^@\s]+\.[^@\s]+$") {
		throw [System.ArgumentException]::new("กรุณากรอกอีเมลที่ถูกต้อง")
	}
}

function Get-DashboardStats {
	$counts = Invoke-DatabaseCommand -Query @"
SELECT categories.category_id AS category_id,
	COALESCE(jobs.jobs, 0) AS jobs,
	COALESCE(interests.interests, 0) AS interests
FROM (
	SELECT @agri AS category_id UNION ALL SELECT @retail UNION ALL SELECT @trade
	UNION ALL SELECT @transport UNION ALL SELECT @office UNION ALL SELECT @health
) AS categories
LEFT JOIN (
	SELECT category_id, COUNT(*) AS jobs
	FROM employer_submissions
	GROUP BY category_id
) AS jobs ON jobs.category_id = categories.category_id
LEFT JOIN (
	SELECT category_id, COUNT(*) AS interests
	FROM candidate_interests
	GROUP BY category_id
) AS interests ON interests.category_id = categories.category_id
ORDER BY CASE categories.category_id
	WHEN @agri THEN 1 WHEN @retail THEN 2 WHEN @trade THEN 3
	WHEN @transport THEN 4 WHEN @office THEN 5 WHEN @health THEN 6 END;
"@ -Parameters @{
		agri = "agri"
		retail = "retail"
		trade = "trade"
		transport = "transport"
		office = "office"
		health = "health"
	} -Rows

	$chartCategories = @()
	$totalJobs = 0
	$totalInterests = 0
	for ($index = 0; $index -lt $script:Categories.Count; $index++) {
		$count = $counts[$index]
		$totalJobs += $count.jobs
		$totalInterests += $count.interests
		$chartCategories += [pscustomobject]@{
			id = $script:Categories[$index].id
			name = $script:Categories[$index].name
			jobs = $count.jobs
			interests = $count.interests
			color = $script:Categories[$index].color
		}
	}

	return [pscustomobject]@{
		categories = $chartCategories
		totalJobs = $totalJobs
		totalInterests = $totalInterests
		categoryCount = $script:Categories.Count
	}
}

function Get-CurrentUnixTime {
	return [long]([DateTime]::UtcNow - [DateTime]::SpecifyKind([DateTime]"1970-01-01", [DateTimeKind]::Utc)).TotalSeconds
}

function New-PasswordCredentials {
	param([Parameter(Mandatory = $true)][string]$Password)

	$salt = New-Object byte[] 16
	$random = [System.Security.Cryptography.RandomNumberGenerator]::Create()
	try {
		$random.GetBytes($salt)
	}
	finally {
		$random.Dispose()
	}
	$deriver = New-Object System.Security.Cryptography.Rfc2898DeriveBytes($Password, $salt, 210000)
	try {
		return [pscustomobject]@{
			salt = [Convert]::ToBase64String($salt)
			hash = [Convert]::ToBase64String($deriver.GetBytes(32))
		}
	}
	finally {
		$deriver.Dispose()
	}
}

function Test-Password {
	param(
		[Parameter(Mandatory = $true)][string]$Password,
		[Parameter(Mandatory = $true)][string]$Salt,
		[Parameter(Mandatory = $true)][string]$ExpectedHash
	)

	try {
		$saltBytes = [Convert]::FromBase64String($Salt)
		$expectedBytes = [Convert]::FromBase64String($ExpectedHash)
	}
	catch {
		throw "บัญชีผู้ใช้มีข้อมูลรหัสผ่านที่ไม่ถูกต้อง"
	}
	$deriver = New-Object System.Security.Cryptography.Rfc2898DeriveBytes($Password, $saltBytes, 210000)
	try {
		$actualBytes = $deriver.GetBytes($expectedBytes.Length)
		$difference = 0
		for ($index = 0; $index -lt $expectedBytes.Length; $index++) {
			$difference = $difference -bor ($actualBytes[$index] -bxor $expectedBytes[$index])
		}
		return $difference -eq 0
	}
	finally {
		$deriver.Dispose()
	}
}

function Get-SessionTokenHash {
	param([Parameter(Mandatory = $true)][string]$Token)

	$sha = [System.Security.Cryptography.SHA256]::Create()
	try {
		$bytes = [System.Text.Encoding]::UTF8.GetBytes($Token)
		return [Convert]::ToBase64String($sha.ComputeHash($bytes))
	}
	finally {
		$sha.Dispose()
	}
}

function Get-PasswordResetMailConfiguration {
	$hostName = [string]$env:NEXTSTEP_SMTP_HOST
	$fromAddress = [string]$env:NEXTSTEP_SMTP_FROM
	$username = [string]$env:NEXTSTEP_SMTP_USERNAME
	$password = [string]$env:NEXTSTEP_SMTP_PASSWORD
	$port = 587
	if (-not [string]::IsNullOrWhiteSpace($env:NEXTSTEP_SMTP_PORT) -and -not [int]::TryParse($env:NEXTSTEP_SMTP_PORT, [ref]$port)) {
		throw "NEXTSTEP_SMTP_PORT ต้องเป็นตัวเลข"
	}
	if ($port -lt 1 -or $port -gt 65535 -or [string]::IsNullOrWhiteSpace($hostName) -or [string]::IsNullOrWhiteSpace($fromAddress)) {
		throw "กรุณาตั้งค่า NEXTSTEP_SMTP_HOST, NEXTSTEP_SMTP_FROM และ NEXTSTEP_SMTP_PORT ให้ถูกต้อง"
	}
	Assert-Email $fromAddress
	if ([string]::IsNullOrWhiteSpace($username) -ne [string]::IsNullOrWhiteSpace($password)) {
		throw "ต้องตั้งค่า NEXTSTEP_SMTP_USERNAME และ NEXTSTEP_SMTP_PASSWORD พร้อมกัน"
	}
	return @{
		host = $hostName
		port = $port
		from = $fromAddress
		username = $username
		password = $password
	}
}

function Send-PasswordResetEmail {
	param([hashtable]$Configuration, [string]$Email, [string]$Name, [string]$ResetUrl)

	$message = New-Object System.Net.Mail.MailMessage
	$client = New-Object System.Net.Mail.SmtpClient($Configuration.host, [int]$Configuration.port)
	try {
		$message.From = New-Object System.Net.Mail.MailAddress($Configuration.from)
		[void]$message.To.Add($Email)
		$message.Subject = "รีเซ็ตรหัสผ่าน NEXTSTEP"
		$message.SubjectEncoding = [System.Text.Encoding]::UTF8
		$message.BodyEncoding = [System.Text.Encoding]::UTF8
		$message.IsBodyHtml = $true
		$escapedName = [System.Net.WebUtility]::HtmlEncode($Name)
		$escapedUrl = [System.Net.WebUtility]::HtmlEncode($ResetUrl)
		$message.Body = "<p>สวัสดี $escapedName</p><p>มีคำขอรีเซ็ตรหัสผ่านบัญชี NEXTSTEP ของคุณ ลิงก์นี้ใช้ได้ 30 นาทีและใช้ได้ครั้งเดียว</p><p><a href=`"$escapedUrl`">ตั้งรหัสผ่านใหม่</a></p><p>หากคุณไม่ได้ร้องขอ สามารถละเว้นอีเมลนี้ได้</p>"
		$client.EnableSsl = $true
		$client.Timeout = 15000
		if (-not [string]::IsNullOrWhiteSpace($Configuration.username)) {
			$client.UseDefaultCredentials = $false
			$client.Credentials = New-Object System.Net.NetworkCredential($Configuration.username, $Configuration.password)
		}
		$client.Send($message)
	}
	finally {
		$message.Dispose()
		$client.Dispose()
	}
}

function Complete-PasswordReset {
	param([string]$TokenHash, [string]$Salt, [string]$PasswordHash)

	$connection = New-DatabaseConnection
	$transaction = $connection.BeginTransaction()
	try {
		$now = Get-CurrentUnixTime
		$lookup = $connection.CreateCommand()
		try {
			$lookup.Transaction = $transaction
			$lookup.CommandText = "SELECT user_id FROM password_reset_tokens WHERE token_hash = @tokenHash AND expires_at > @now LIMIT 1;"
			[void]$lookup.Parameters.AddWithValue("@tokenHash", $TokenHash)
			[void]$lookup.Parameters.AddWithValue("@now", $now)
			$userId = $lookup.ExecuteScalar()
		}
		finally {
			$lookup.Dispose()
		}
		if ($null -eq $userId -or $userId -is [DBNull]) {
			$transaction.Rollback()
			return $false
		}
		$update = $connection.CreateCommand()
		try {
			$update.Transaction = $transaction
			$update.CommandText = "UPDATE user_accounts SET password_salt = @salt, password_hash = @hash WHERE id = @userId;"
			[void]$update.Parameters.AddWithValue("@salt", $Salt)
			[void]$update.Parameters.AddWithValue("@hash", $PasswordHash)
			[void]$update.Parameters.AddWithValue("@userId", [int]$userId)
			if ($update.ExecuteNonQuery() -ne 1) {
				throw "ไม่พบบัญชีผู้ใช้สำหรับรีเซ็ตรหัสผ่าน"
			}
		}
		finally {
			$update.Dispose()
		}
		foreach ($query in @(
			"DELETE FROM password_reset_tokens WHERE user_id = @userId;",
			"DELETE FROM auth_sessions WHERE user_id = @userId;"
		)) {
			$command = $connection.CreateCommand()
			try {
				$command.Transaction = $transaction
				$command.CommandText = $query
				[void]$command.Parameters.AddWithValue("@userId", [int]$userId)
				[void]$command.ExecuteNonQuery()
			}
			finally {
				$command.Dispose()
			}
		}
		$transaction.Commit()
		return $true
	}
	catch {
		if ($transaction.Connection) {
			$transaction.Rollback()
		}
		throw
	}
	finally {
		$transaction.Dispose()
		$connection.Close()
		$connection.Dispose()
	}
}

function ConvertFrom-SecureStringToPlainText {
	param([System.Security.SecureString]$Value)

	$pointer = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($Value)
	try {
		return [System.Runtime.InteropServices.Marshal]::PtrToStringBSTR($pointer)
	}
	finally {
		[System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($pointer)
	}
}

function Set-AdminAccount {
	if ([string]::IsNullOrWhiteSpace($script:AdminEmail)) {
		throw "กรุณากำหนดอีเมลผู้ดูแลระบบ"
	}
	Assert-Email $script:AdminEmail
	$password = Read-Host "ตั้งรหัสผ่านผู้ดูแลระบบ (อย่างน้อย 12 ตัวอักษร)" -AsSecureString
	$confirmation = Read-Host "กรอกรหัสผ่านอีกครั้ง" -AsSecureString
	$plainPassword = ConvertFrom-SecureStringToPlainText $password
	$plainConfirmation = ConvertFrom-SecureStringToPlainText $confirmation
	if ($plainPassword.Length -lt 12) {
		throw "รหัสผ่านต้องมีอย่างน้อย 12 ตัวอักษร"
	}
	if (-not [string]::Equals($plainPassword, $plainConfirmation, [System.StringComparison]::Ordinal)) {
		throw "รหัสผ่านที่กรอกไม่ตรงกัน"
	}
	$credentials = New-PasswordCredentials $plainPassword
	$existing = Invoke-DatabaseCommand -Query "SELECT id FROM user_accounts WHERE email = @email LIMIT 1;" -Parameters @{ email = $script:AdminEmail.ToLowerInvariant() } -Rows
	if ($existing.Count -gt 0) {
		[void](Invoke-DatabaseCommand -Query "UPDATE user_accounts SET password_salt = @salt, password_hash = @hash WHERE id = @id;" -Parameters @{
			salt = $credentials.salt
			hash = $credentials.hash
			id = [int]$existing[0].id
		})
	}
	else {
		[void](Invoke-DatabaseCommand -Query @"
INSERT INTO user_accounts (full_name, email, password_salt, password_hash)
VALUES (@name, @email, @salt, @hash);
"@ -Parameters @{
			name = "ผู้ดูแลระบบ"
			email = $script:AdminEmail.ToLowerInvariant()
			salt = $credentials.salt
			hash = $credentials.hash
		})
	}
	$plainPassword = $null
	$plainConfirmation = $null
	Write-Output "ตั้งค่าบัญชีผู้ดูแล $($script:AdminEmail) เรียบร้อยแล้ว"
}

function New-AuthenticatedSession {
	param($Context, [int]$UserId, [bool]$RememberMe = $false)

	$tokenBytes = New-Object byte[] 32
	$random = [System.Security.Cryptography.RandomNumberGenerator]::Create()
	try {
		$random.GetBytes($tokenBytes)
	}
	finally {
		$random.Dispose()
	}
	$token = [Convert]::ToBase64String($tokenBytes).TrimEnd("=").Replace("+", "-").Replace("/", "_")
	$maxAge = if ($RememberMe) { 2592000 } else { 43200 }
	$expiresAt = (Get-CurrentUnixTime) + $maxAge
	[void](Invoke-DatabaseCommand -Query "DELETE FROM auth_sessions WHERE expires_at <= @now;" -Parameters @{ now = (Get-CurrentUnixTime) })
	[void](Invoke-DatabaseCommand -Query "INSERT INTO auth_sessions (token_hash, user_id, expires_at) VALUES (@tokenHash, @userId, @expiresAt);" -Parameters @{
		tokenHash = (Get-SessionTokenHash $token)
		userId = $UserId
		expiresAt = $expiresAt
	})
	$Context.Response.Headers.Add("Set-Cookie", "nextstep_session=$token; Path=/; HttpOnly; SameSite=Strict; Max-Age=$maxAge")
}

function Get-AuthenticatedUser {
	param($Request)

	$cookie = $Request.Cookies["nextstep_session"]
	if ($null -eq $cookie -or [string]::IsNullOrWhiteSpace($cookie.Value)) {
		return $null
	}
	$rows = Invoke-DatabaseCommand -Query @"
SELECT user_accounts.id, user_accounts.full_name, user_accounts.email
FROM auth_sessions
JOIN user_accounts ON user_accounts.id = auth_sessions.user_id
WHERE auth_sessions.token_hash = @tokenHash AND auth_sessions.expires_at > @now
LIMIT 1;
"@ -Parameters @{
		tokenHash = (Get-SessionTokenHash $cookie.Value)
		now = (Get-CurrentUnixTime)
	} -Rows
	if ($rows.Count -eq 0) {
		return $null
	}
	return $rows[0]
}

function Test-IsAdmin {
	param($User)

	$adminEmail = [string]$script:AdminEmail
	return -not [string]::IsNullOrWhiteSpace($adminEmail) -and [string]::Equals(
		[string]$User.email,
		$adminEmail.Trim(),
		[System.StringComparison]::OrdinalIgnoreCase
	)
}

function Get-SessionResponse {
	param($User)

	$avatar = ""
	if ($User.PSObject.Properties["id"]) {
		$profile = Invoke-DatabaseCommand -Query "SELECT COALESCE(avatar_data, '') AS avatar FROM user_profiles WHERE user_id = @userId LIMIT 1;" -Parameters @{ userId = [int]$User.id } -Rows
		if ($profile.Count -gt 0) {
			$avatar = [string]$profile[0].avatar
		}
	}
	return [pscustomobject]@{
		authenticated = $true
		name = $User.full_name
		email = $User.email
		isAdmin = (Test-IsAdmin $User)
		avatar = $avatar
	}
}

function Handle-AuthRequest {
	param($Context)

	$request = $Context.Request
	$response = $Context.Response
	$path = $request.Url.AbsolutePath
	if ($request.HttpMethod -eq "POST" -and $path -eq "/api/auth/password-reset/request") {
		$data = Read-JsonBody $request
		$email = (Get-FieldValue $data "email" "อีเมล" 254).ToLowerInvariant()
		Assert-Email $email
		try {
			$mailConfiguration = Get-PasswordResetMailConfiguration
		}
		catch {
			Write-Output "Password reset is unavailable: $($_.Exception.Message)"
			Write-JsonResponse $response 503 ([pscustomobject]@{ error = "ระบบส่งอีเมลยังไม่พร้อม กรุณาติดต่อผู้ดูแลระบบ" })
			return
		}
		$publicUri = $null
		if (-not [System.Uri]::TryCreate($script:PublicUrl, [System.UriKind]::Absolute, [ref]$publicUri) -or $publicUri.Scheme -notin @("http", "https") -or $publicUri.AbsolutePath -ne "/" -or $publicUri.UserInfo -or $publicUri.Query -or $publicUri.Fragment) {
			Write-Output "Password reset is unavailable: NEXTSTEP_PUBLIC_URL is not a valid HTTP(S) base URL"
			Write-JsonResponse $response 503 ([pscustomobject]@{ error = "ระบบรีเซ็ตรหัสผ่านยังไม่พร้อม กรุณาติดต่อผู้ดูแลระบบ" })
			return
		}
		$user = Invoke-DatabaseCommand -Query "SELECT id, full_name, email FROM user_accounts WHERE email = @email LIMIT 1;" -Parameters @{ email = $email } -Rows
		if ($user.Count -gt 0) {
			$now = Get-CurrentUnixTime
			[void](Invoke-DatabaseCommand -Query "DELETE FROM password_reset_tokens WHERE expires_at <= @now;" -Parameters @{ now = $now })
			$recent = Invoke-DatabaseCommand -Query "SELECT requested_at FROM password_reset_tokens WHERE user_id = @userId LIMIT 1;" -Parameters @{ userId = [int]$user[0].id } -Rows
			if ($recent.Count -eq 0 -or ([long]$recent[0].requested_at) -le ($now - 60)) {
				$tokenBytes = New-Object byte[] 32
				$random = [System.Security.Cryptography.RandomNumberGenerator]::Create()
				try {
					$random.GetBytes($tokenBytes)
				}
				finally {
					$random.Dispose()
				}
				$token = [Convert]::ToBase64String($tokenBytes).TrimEnd("=").Replace("+", "-").Replace("/", "_")
				$tokenHash = Get-SessionTokenHash $token
				[void](Invoke-DatabaseCommand -Query @"
INSERT OR REPLACE INTO password_reset_tokens (user_id, token_hash, expires_at, requested_at)
VALUES (@userId, @tokenHash, @expiresAt, @requestedAt);
"@ -Parameters @{
					userId = [int]$user[0].id
					tokenHash = $tokenHash
					expiresAt = $now + 1800
					requestedAt = $now
				})
				$resetUrl = "$($script:PublicUrl)/reset-password.html?token=$token"
				try {
					Send-PasswordResetEmail $mailConfiguration $email ([string]$user[0].full_name) $resetUrl
				}
				catch {
					[void](Invoke-DatabaseCommand -Query "DELETE FROM password_reset_tokens WHERE token_hash = @tokenHash;" -Parameters @{ tokenHash = $tokenHash })
					Write-Output "Password reset email delivery failed: $($_.Exception.Message)"
					Write-JsonResponse $response 503 ([pscustomobject]@{ error = "ส่งอีเมลรีเซ็ตรหัสผ่านไม่สำเร็จ กรุณาลองใหม่ภายหลัง" })
					return
				}
			}
		}
		Write-JsonResponse $response 200 ([pscustomobject]@{ message = "หากอีเมลนี้มีบัญชีอยู่ ระบบจะส่งลิงก์รีเซ็ตรหัสผ่านให้ ลิงก์มีอายุ 30 นาที" })
		return
	}
	if ($request.HttpMethod -eq "POST" -and $path -eq "/api/auth/password-reset/complete") {
		$data = Read-JsonBody $request
		$token = Get-FieldValue $data "token" "ลิงก์รีเซ็ตรหัสผ่าน" 128
		$password = Get-FieldValue $data "password" "รหัสผ่านใหม่" 128
		$confirmation = Get-FieldValue $data "confirmation" "ยืนยันรหัสผ่านใหม่" 128
		if ($password.Length -lt 12) {
			throw [System.ArgumentException]::new("รหัสผ่านต้องมีอย่างน้อย 12 ตัวอักษร")
		}
		if (-not [string]::Equals($password, $confirmation, [System.StringComparison]::Ordinal)) {
			throw [System.ArgumentException]::new("รหัสผ่านใหม่และการยืนยันไม่ตรงกัน")
		}
		$credentials = New-PasswordCredentials $password
		if (-not (Complete-PasswordReset (Get-SessionTokenHash $token) $credentials.salt $credentials.hash)) {
			Write-JsonResponse $response 400 ([pscustomobject]@{ error = "ลิงก์รีเซ็ตรหัสผ่านไม่ถูกต้องหรือหมดอายุ กรุณาขอลิงก์ใหม่" })
			return
		}
		Write-JsonResponse $response 200 ([pscustomobject]@{ message = "ตั้งรหัสผ่านใหม่เรียบร้อยแล้ว กรุณาเข้าสู่ระบบอีกครั้ง" })
		return
	}
	if ($request.HttpMethod -eq "POST" -and $path -eq "/api/auth/register") {
		$data = Read-JsonBody $request
		$name = Get-FieldValue $data "name" "ชื่อ" 120
		$nickname = Get-FieldValue $data "nickname" "ชื่อเล่น" 60 -Optional
		$phone = Get-FieldValue $data "phone" "เบอร์โทรศัพท์" 40 -Optional
		$email = (Get-FieldValue $data "email" "อีเมล" 254).ToLowerInvariant()
		$password = Get-FieldValue $data "password" "รหัสผ่าน" 128
		Assert-Email $email
		if ([string]::Equals($email, $script:AdminEmail, [System.StringComparison]::OrdinalIgnoreCase)) {
			Write-JsonResponse $response 403 ([pscustomobject]@{ error = "บัญชีผู้ดูแลต้องตั้งค่าจากเครื่องเซิร์ฟเวอร์เท่านั้น" })
			return
		}
		if ($password.Length -lt 12) {
			throw [System.ArgumentException]::new("รหัสผ่านต้องมีอย่างน้อย 12 ตัวอักษร")
		}
		$credentials = New-PasswordCredentials $password
		try {
			[void](Invoke-DatabaseCommand -Query @"
INSERT INTO user_accounts (full_name, email, password_salt, password_hash)
VALUES (@name, @email, @salt, @hash);
"@ -Parameters @{
				name = $name
				email = $email
				salt = $credentials.salt
				hash = $credentials.hash
			})
		}
		catch {
			if ($_.Exception.Message -match "UNIQUE constraint failed: user_accounts.email") {
				Write-JsonResponse $response 409 ([pscustomobject]@{ error = "อีเมลนี้มีบัญชีแล้ว กรุณาเข้าสู่ระบบ" })
				return
			}
			throw
		}
		$user = Invoke-DatabaseCommand -Query "SELECT id, full_name, email FROM user_accounts WHERE email = @email LIMIT 1;" -Parameters @{ email = $email } -Rows
		[void](Invoke-DatabaseCommand -Query @"
INSERT OR REPLACE INTO user_profiles (user_id, nickname, phone, avatar_data, updated_at)
VALUES (@userId, @nickname, @phone, '', CURRENT_TIMESTAMP);
"@ -Parameters @{
			userId = [int]$user[0].id
			nickname = $nickname
			phone = $phone
		})
		New-AuthenticatedSession $Context ([int]$user[0].id)
		Write-JsonResponse $response 201 (Get-SessionResponse $user[0])
		return
	}
	if ($request.HttpMethod -eq "POST" -and $path -eq "/api/auth/login") {
		$data = Read-JsonBody $request
		$email = (Get-FieldValue $data "email" "อีเมล" 254).ToLowerInvariant()
		$password = Get-FieldValue $data "password" "รหัสผ่าน" 128
		$rememberMe = Get-FieldValue $data "rememberMe" "ตัวเลือกจดจำการเข้าสู่ระบบ" 5 -Optional
		if ($rememberMe -notin @("", "true", "false")) {
			throw [System.ArgumentException]::new("ตัวเลือกจดจำการเข้าสู่ระบบไม่ถูกต้อง")
		}
		$accountType = Get-FieldValue $data "accountType" "ประเภทบัญชี" 16 -Optional
		if ([string]::IsNullOrWhiteSpace($accountType)) {
			$accountType = "user"
		}
		if ($accountType -notin @("user", "admin")) {
			throw [System.ArgumentException]::new("ประเภทบัญชีไม่ถูกต้อง")
		}
		Assert-Email $email
		$user = Invoke-DatabaseCommand -Query "SELECT id, full_name, email, password_salt, password_hash FROM user_accounts WHERE email = @email LIMIT 1;" -Parameters @{ email = $email } -Rows
		if ($user.Count -eq 0 -or -not (Test-Password $password $user[0].password_salt $user[0].password_hash)) {
			Write-JsonResponse $response 401 ([pscustomobject]@{ error = "อีเมลหรือรหัสผ่านไม่ถูกต้อง" })
			return
		}
		$isAdmin = Test-IsAdmin $user[0]
		if (($accountType -eq "admin") -ne $isAdmin) {
			$message = if ($isAdmin) { "บัญชีผู้ดูแลระบบ กรุณาใช้หน้าเข้าสู่ระบบแอดมิน" } else { "บัญชีนี้ไม่มีสิทธิ์ผู้ดูแลระบบ" }
			Write-JsonResponse $response 403 ([pscustomobject]@{ error = $message })
			return
		}
		New-AuthenticatedSession $Context ([int]$user[0].id) ($accountType -eq "user" -and $rememberMe -eq "true")
		Write-JsonResponse $response 200 (Get-SessionResponse $user[0])
		return
	}
	if ($request.HttpMethod -eq "GET" -and $path -eq "/api/auth/session") {
		$user = Get-AuthenticatedUser $request
		if ($null -eq $user) {
			Write-JsonResponse $response 200 ([pscustomobject]@{ authenticated = $false })
			return
		}
		Write-JsonResponse $response 200 (Get-SessionResponse $user)
		return
	}
	if ($request.HttpMethod -eq "POST" -and $path -eq "/api/auth/logout") {
		$cookie = $request.Cookies["nextstep_session"]
		if ($null -ne $cookie -and -not [string]::IsNullOrWhiteSpace($cookie.Value)) {
			[void](Invoke-DatabaseCommand -Query "DELETE FROM auth_sessions WHERE token_hash = @tokenHash;" -Parameters @{ tokenHash = (Get-SessionTokenHash $cookie.Value) })
		}
		$response.Headers.Add("Set-Cookie", "nextstep_session=; Path=/; HttpOnly; SameSite=Strict; Max-Age=0")
		Write-JsonResponse $response 200 ([pscustomobject]@{ authenticated = $false })
		return
	}
	Write-JsonResponse $response 404 ([pscustomobject]@{ error = "ไม่พบ API ที่ร้องขอ" })
}

function Get-ValidatedFileData {
	param(
		[Parameter(Mandatory = $true)]$Data,
		[Parameter(Mandatory = $true)][string]$ExpectedType,
		[Parameter(Mandatory = $true)][string]$Label
	)

	$value = Get-FieldValue $Data "data" $Label 1500000
	if ($value -notmatch '^data:([a-zA-Z0-9.+-]+/[a-zA-Z0-9.+-]+);base64,([A-Za-z0-9+/]+={0,2})$' -or $Matches[1] -ne $ExpectedType) {
		throw [System.ArgumentException]::new("รูปแบบไฟล์$Labelไม่ถูกต้อง")
	}
	try {
		$bytes = [Convert]::FromBase64String($Matches[2])
	}
	catch {
		throw [System.ArgumentException]::new("ข้อมูลไฟล์$Labelไม่ถูกต้อง")
	}
	if ($bytes.Length -lt 1 -or $bytes.Length -gt 1048576) {
		throw [System.ArgumentException]::new("ไฟล์$Labelต้องมีขนาดไม่เกิน 1 MB")
	}
	return [pscustomobject]@{ data = $value; size = $bytes.Length }
}

function Get-CandidateProfile {
	param([int]$UserId)

	$rows = Invoke-DatabaseCommand -Query @"
SELECT user_accounts.full_name, user_accounts.email,
	COALESCE(user_profiles.nickname, '') AS nickname,
	COALESCE(user_profiles.phone, '') AS phone,
	COALESCE(user_profiles.avatar_data, '') AS avatar,
	COALESCE(user_profiles.updated_at, user_accounts.created_at) AS updated_at
FROM user_accounts
LEFT JOIN user_profiles ON user_profiles.user_id = user_accounts.id
WHERE user_accounts.id = @userId
LIMIT 1;
"@ -Parameters @{ userId = $UserId } -Rows
	if ($rows.Count -eq 0) {
		return $null
	}
	$documents = Invoke-DatabaseCommand -Query @"
SELECT id, file_name AS name, content_type AS type, file_size AS size, created_at
FROM user_documents WHERE user_id = @userId ORDER BY created_at DESC, id DESC;
"@ -Parameters @{ userId = $UserId } -Rows
	$documentList = New-Object System.Collections.Generic.List[object]
	foreach ($document in $documents) {
		$documentList.Add([pscustomobject]@{
			id = $document.id
			name = $document.name
			type = $document.type
			size = $document.size
			createdAt = $document.created_at
		})
	}
	return [pscustomobject]@{
		profile = [pscustomobject]@{
			fullName = $rows[0].full_name
			email = $rows[0].email
			nickname = $rows[0].nickname
			phone = $rows[0].phone
			avatar = $rows[0].avatar
			updatedAt = $rows[0].updated_at
		}
		documents = $documentList
	}
}

function Save-CandidateProfile {
	param([int]$UserId, $Data)

	$fullName = Get-FieldValue $Data "fullName" "ชื่อ-นามสกุล" 120
	$nickname = Get-FieldValue $Data "nickname" "ชื่อเล่น" 60 -Optional
	$phone = Get-FieldValue $Data "phone" "เบอร์โทรศัพท์" 40 -Optional
	$avatar = Get-FieldValue $Data "avatar" "รูปโปรไฟล์" 1500000 -Optional
	if ($avatar) {
		if ($avatar -notmatch '^data:(image/jpeg|image/png|image/webp);base64,') {
			throw [System.ArgumentException]::new("รองรับรูปโปรไฟล์ JPG, PNG หรือ WEBP เท่านั้น")
		}
		$avatarType = $Matches[1]
		$avatarData = Get-ValidatedFileData ([pscustomobject]@{ data = $avatar }) $avatarType "รูปโปรไฟล์"
	}
	else {
		$avatarData = [pscustomobject]@{ data = "" }
	}
	[void](Invoke-DatabaseCommand -Query "UPDATE user_accounts SET full_name = @fullName WHERE id = @userId;" -Parameters @{
		fullName = $fullName
		userId = $UserId
	})
	[void](Invoke-DatabaseCommand -Query @"
INSERT OR REPLACE INTO user_profiles (user_id, nickname, phone, avatar_data, updated_at)
VALUES (@userId, @nickname, @phone, @avatar, CURRENT_TIMESTAMP);
"@ -Parameters @{
		userId = $UserId
		nickname = $nickname
		phone = $phone
		avatar = $avatarData.data
	})
}

function Save-CandidateDocument {
	param([int]$UserId, $Data)

	$name = Get-FieldValue $Data "name" "ชื่อเอกสาร" 200
	if ($name -match '[\\/:*?"<>|]' -or [System.IO.Path]::GetFileName($name) -ne $name) {
		throw [System.ArgumentException]::new("ชื่อเอกสารไม่ถูกต้อง")
	}
	$extension = [System.IO.Path]::GetExtension($name).ToLowerInvariant()
	$typeByExtension = @{
		".pdf" = "application/pdf"
		".doc" = "application/msword"
		".docx" = "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
		".jpg" = "image/jpeg"
		".jpeg" = "image/jpeg"
		".png" = "image/png"
	}
	if (-not $typeByExtension.ContainsKey($extension)) {
		throw [System.ArgumentException]::new("รองรับเอกสาร PDF, DOC, DOCX, JPG หรือ PNG เท่านั้น")
	}
	$fileData = Get-ValidatedFileData $Data $typeByExtension[$extension] "เอกสาร"
	[void](Invoke-DatabaseCommand -Query @"
INSERT INTO user_documents (user_id, file_name, content_type, file_size, file_data)
VALUES (@userId, @name, @type, @size, @data);
"@ -Parameters @{
		userId = $UserId
		name = $name
		type = $typeByExtension[$extension]
		size = $fileData.size
		data = $fileData.data
	})
}

function Get-UserDocument {
	param([int]$UserId, [int]$DocumentId)

	$rows = Invoke-DatabaseCommand -Query @"
SELECT file_name AS name, content_type AS type, file_data AS data
FROM user_documents WHERE id = @documentId AND user_id = @userId LIMIT 1;
"@ -Parameters @{ documentId = $DocumentId; userId = $UserId } -Rows
	if ($rows.Count -eq 0) {
		return $null
	}
	return $rows[0]
}

function Get-AdminProfiles {
	$users = Invoke-DatabaseCommand -Query @"
SELECT user_accounts.id AS user_id, user_accounts.full_name, user_accounts.email,
	COALESCE(user_profiles.nickname, '') AS nickname,
	COALESCE(user_profiles.phone, '') AS phone,
	CASE WHEN COALESCE(user_profiles.avatar_data, '') = '' THEN 0 ELSE 1 END AS has_avatar,
	COALESCE(user_profiles.updated_at, user_accounts.created_at) AS updated_at
FROM user_accounts
LEFT JOIN user_profiles ON user_profiles.user_id = user_accounts.id
ORDER BY user_accounts.created_at DESC;
"@ -Rows
	$documents = Invoke-DatabaseCommand -Query @"
SELECT id, user_id, file_name AS name, content_type AS type, file_size AS size, created_at
FROM user_documents ORDER BY created_at DESC, id DESC;
"@ -Rows
	$documentsByUser = @{}
	foreach ($document in $documents) {
		$key = [string]$document.user_id
		if (-not $documentsByUser.ContainsKey($key)) {
			$documentsByUser[$key] = @()
		}
		$documentsByUser[$key] += [pscustomobject]@{
			id = $document.id
			name = $document.name
			type = $document.type
			size = $document.size
			createdAt = $document.created_at
		}
	}
	$profiles = @()
	foreach ($user in $users) {
		$key = [string]$user.user_id
		$userDocuments = New-Object System.Collections.Generic.List[object]
		if ($documentsByUser.ContainsKey($key)) {
			foreach ($document in $documentsByUser[$key]) {
				$userDocuments.Add($document)
			}
		}
		$profiles += [pscustomobject]@{
			userId = $user.user_id
			fullName = $user.full_name
			email = $user.email
			nickname = $user.nickname
			phone = $user.phone
			hasAvatar = ([int]$user.has_avatar -eq 1)
			updatedAt = $user.updated_at
			documents = $userDocuments
		}
	}
	return ,$profiles
}

function Get-JobCatalog {
	$rows = Invoke-DatabaseCommand -Query @"
SELECT job_catalog.job_id, job_catalog.source, job_catalog.company_name, job_catalog.job_title,
	job_catalog.location, job_catalog.salary,
	COALESCE(job_document_requirements.requirements_json, '[]') AS requirements_json
FROM job_catalog
LEFT JOIN job_document_requirements ON job_document_requirements.job_id = job_catalog.job_id
ORDER BY job_catalog.source, job_catalog.job_id;
"@ -Rows
	$jobs = @()
	foreach ($row in $rows) {
		$jobs += [pscustomobject]@{
			jobId = $row.job_id
			source = $row.source
			company = $row.company_name
			title = $row.job_title
			location = $row.location
			salary = $row.salary
			requirements = @((ConvertFrom-Json -InputObject ([string]$row.requirements_json)) | ForEach-Object { [string]$_ })
		}
	}
	return ,$jobs
}

function Save-JobDocumentRequirements {
	param([string]$JobId, $Data)

	$job = Invoke-DatabaseCommand -Query "SELECT job_id FROM job_catalog WHERE job_id = @jobId LIMIT 1;" -Parameters @{ jobId = $JobId } -Rows
	if ($job.Count -eq 0) {
		throw [System.ArgumentException]::new("ไม่พบตำแหน่งงาน")
	}
	$property = $Data.PSObject.Properties["requirements"]
	$requirements = @()
	if ($null -ne $property -and $null -ne $property.Value) {
		$requirements = @($property.Value)
	}
	if ($requirements.Count -gt 10) {
		throw [System.ArgumentException]::new("ระบุเอกสารที่ต้องการได้ไม่เกิน 10 รายการ")
	}
	$validated = New-Object System.Collections.Generic.List[string]
	foreach ($item in $requirements) {
		$value = ([string]$item).Trim()
		if ([string]::IsNullOrWhiteSpace($value) -or $value.Length -gt 140) {
			throw [System.ArgumentException]::new("ชื่อเอกสารต้องมีความยาว 1 ถึง 140 ตัวอักษร")
		}
		if ($validated.Contains($value)) {
			throw [System.ArgumentException]::new("รายการเอกสารซ้ำกัน")
		}
		$validated.Add($value)
	}
	$json = ConvertTo-Json @($validated.ToArray()) -Compress
	[void](Invoke-DatabaseCommand -Query @"
INSERT OR REPLACE INTO job_document_requirements (job_id, requirements_json, updated_at)
VALUES (@jobId, @requirements, CURRENT_TIMESTAMP);
"@ -Parameters @{ jobId = $JobId; requirements = $json })
	return $true
}

function Get-CandidateJobRecords {
	param([int]$UserId)

	$rows = Invoke-DatabaseCommand -Query @"
SELECT candidate_job_records.id, candidate_job_records.job_id, candidate_job_records.record_type,
	candidate_job_records.status, candidate_job_records.document_ids_json, candidate_job_records.created_at,
	job_catalog.source, job_catalog.company_name, job_catalog.job_title, job_catalog.location, job_catalog.salary,
	COALESCE(job_document_requirements.requirements_json, '[]') AS requirements_json
FROM candidate_job_records
JOIN job_catalog ON job_catalog.job_id = candidate_job_records.job_id
LEFT JOIN job_document_requirements ON job_document_requirements.job_id = candidate_job_records.job_id
WHERE candidate_job_records.user_id = @userId
ORDER BY candidate_job_records.created_at DESC, candidate_job_records.id DESC;
"@ -Parameters @{ userId = $UserId } -Rows
	$records = @()
	foreach ($row in $rows) {
		$documents = @()
		$submitted = @((ConvertFrom-Json -InputObject ([string]$row.document_ids_json)) | ForEach-Object { $_ })
		foreach ($item in $submitted) {
			$document = Invoke-DatabaseCommand -Query "SELECT id, file_name AS name FROM user_documents WHERE id = @documentId AND user_id = @userId LIMIT 1;" -Parameters @{
				documentId = [int]$item.documentId
				userId = $UserId
			} -Rows
			if ($document.Count -gt 0) {
				$documents += [pscustomobject]@{
					id = $document[0].id
					name = $document[0].name
					requirement = [string]$item.requirement
				}
			}
		}
		$records += [pscustomobject]@{
			id = $row.id
			jobId = $row.job_id
			source = $row.source
			title = $row.job_title
			company = $row.company_name
			location = $row.location
			salary = $row.salary
			recordType = $row.record_type
			status = $row.status
			requirements = @((ConvertFrom-Json -InputObject ([string]$row.requirements_json)) | ForEach-Object { [string]$_ })
			documents = $documents
			createdAt = $row.created_at
		}
	}
	return ,$records
}

function Save-CandidateJobRecord {
	param([int]$UserId, $Data)

	$jobId = Get-FieldValue $Data "jobId" "ตำแหน่งงาน" 32
	$recordType = Get-FieldValue $Data "recordType" "ประเภทรายการ" 16
	if ($recordType -notin @("interest", "application")) {
		throw [System.ArgumentException]::new("ประเภทรายการงานไม่ถูกต้อง")
	}
	$job = Invoke-DatabaseCommand -Query "SELECT job_id FROM job_catalog WHERE job_id = @jobId LIMIT 1;" -Parameters @{ jobId = $jobId } -Rows
	if ($job.Count -eq 0) {
		throw [System.ArgumentException]::new("ไม่พบตำแหน่งงานที่เลือก")
	}
	$status = if ($recordType -eq "interest") { "interested" } else { "draft" }
	[void](Invoke-DatabaseCommand -Query @"
INSERT OR IGNORE INTO candidate_job_records (user_id, job_id, record_type, status)
VALUES (@userId, @jobId, @recordType, @status);
"@ -Parameters @{ userId = $UserId; jobId = $jobId; recordType = $recordType; status = $status })
	return Get-CandidateJobRecords $UserId
}

function Submit-CandidateJobApplication {
	param([int]$UserId, [int]$RecordId, $Data)

	$record = Invoke-DatabaseCommand -Query @"
SELECT candidate_job_records.job_id, candidate_job_records.status,
	COALESCE(job_document_requirements.requirements_json, '[]') AS requirements_json
FROM candidate_job_records
LEFT JOIN job_document_requirements ON job_document_requirements.job_id = candidate_job_records.job_id
WHERE candidate_job_records.id = @recordId AND candidate_job_records.user_id = @userId
	AND candidate_job_records.record_type = 'application' LIMIT 1;
"@ -Parameters @{ recordId = $RecordId; userId = $UserId } -Rows
	if ($record.Count -eq 0) {
		throw [System.ArgumentException]::new("ไม่พบรายการสมัครงาน")
	}
	if ($record[0].status -ne "draft") {
		throw [System.ArgumentException]::new("รายการนี้ส่งใบสมัครแล้ว")
	}
	$requiredNames = @((ConvertFrom-Json -InputObject ([string]$record[0].requirements_json)) | ForEach-Object { [string]$_ })
	$property = $Data.PSObject.Properties["documents"]
	$submittedDocuments = @()
	if ($null -ne $property -and $null -ne $property.Value) {
		$submittedDocuments = @($property.Value)
	}
	if ($submittedDocuments.Count -ne $requiredNames.Count) {
		throw [System.ArgumentException]::new("กรุณาแนบเอกสารให้ครบตามที่บริษัทกำหนด (เลือกแล้ว $($submittedDocuments.Count) จาก $($requiredNames.Count) รายการ)")
	}
	$documentIds = New-Object System.Collections.Generic.List[int]
	$documentMap = New-Object System.Collections.Generic.List[object]
	foreach ($requiredName in $requiredNames) {
		$matched = @($submittedDocuments | Where-Object { [string]$_.requirement -ceq [string]$requiredName })
		if ($matched.Count -ne 1) {
			throw [System.ArgumentException]::new("กรุณาเลือกเอกสารสำหรับ: $requiredName")
		}
		$documentId = 0
		if (-not [int]::TryParse([string]$matched[0].documentId, [ref]$documentId)) {
			throw [System.ArgumentException]::new("รายการเอกสารไม่ถูกต้อง")
		}
		if ($documentIds.Contains($documentId)) {
			throw [System.ArgumentException]::new("เอกสารแต่ละไฟล์เลือกซ้ำไม่ได้")
		}
		$ownedDocument = Invoke-DatabaseCommand -Query "SELECT id FROM user_documents WHERE id = @documentId AND user_id = @userId LIMIT 1;" -Parameters @{
			documentId = $documentId
			userId = $UserId
		} -Rows
		if ($ownedDocument.Count -eq 0) {
			throw [System.ArgumentException]::new("เลือกได้เฉพาะเอกสารที่อัปโหลดในโปรไฟล์ของคุณ")
		}
		$documentIds.Add($documentId)
		$documentMap.Add([pscustomobject]@{ requirement = [string]$requiredName; documentId = $documentId })
	}
	$json = ConvertTo-Json @($documentMap.ToArray()) -Compress
	[void](Invoke-DatabaseCommand -Query @"
UPDATE candidate_job_records
SET status = 'submitted', document_ids_json = @documents, updated_at = CURRENT_TIMESTAMP
WHERE id = @recordId AND user_id = @userId AND status = 'draft';
"@ -Parameters @{ documents = $json; recordId = $RecordId; userId = $UserId })
	return Get-CandidateJobRecords $UserId
}

function Get-AdminJobRecords {
	$rows = Invoke-DatabaseCommand -Query @"
SELECT candidate_job_records.id, candidate_job_records.user_id, candidate_job_records.job_id,
	candidate_job_records.record_type, candidate_job_records.status, candidate_job_records.document_ids_json,
	candidate_job_records.created_at, user_accounts.full_name, user_accounts.email,
	COALESCE(user_profiles.nickname, '') AS nickname, COALESCE(user_profiles.phone, '') AS phone,
	job_catalog.company_name, job_catalog.job_title
FROM candidate_job_records
JOIN user_accounts ON user_accounts.id = candidate_job_records.user_id
LEFT JOIN user_profiles ON user_profiles.user_id = user_accounts.id
JOIN job_catalog ON job_catalog.job_id = candidate_job_records.job_id
WHERE candidate_job_records.record_type = 'interest'
	OR candidate_job_records.status <> 'draft'
ORDER BY candidate_job_records.created_at DESC, candidate_job_records.id DESC;
"@ -Rows
	$records = @()
	foreach ($row in $rows) {
		$documents = @()
		foreach ($item in @((ConvertFrom-Json -InputObject ([string]$row.document_ids_json)) | ForEach-Object { $_ })) {
			$document = Invoke-DatabaseCommand -Query "SELECT id, file_name AS name FROM user_documents WHERE id = @documentId AND user_id = @userId LIMIT 1;" -Parameters @{
				documentId = [int]$item.documentId
				userId = [int]$row.user_id
			} -Rows
			if ($document.Count -gt 0) {
				$documents += [pscustomobject]@{
					id = $document[0].id
					name = $document[0].name
					requirement = [string]$item.requirement
				}
			}
		}
		$records += [pscustomobject]@{
			id = $row.id
			userId = $row.user_id
			jobId = $row.job_id
			recordType = $row.record_type
			status = $row.status
			candidateName = $row.full_name
			nickname = $row.nickname
			email = $row.email
			phone = $row.phone
			company = $row.company_name
			title = $row.job_title
			documents = $documents
			createdAt = $row.created_at
		}
	}
	return ,$records
}

function Save-ContactSubmission {
	param($Data)

	$name = Get-FieldValue $Data "name" "ชื่อ" 120
	$email = (Get-FieldValue $Data "email" "อีเมล" 254 -Optional).ToLowerInvariant()
	$phone = Get-FieldValue $Data "phone" "เบอร์โทรศัพท์" 40 -Optional
	$message = Get-FieldValue $Data "message" "ข้อความ" 3000
	if ([string]::IsNullOrWhiteSpace($email) -and [string]::IsNullOrWhiteSpace($phone)) {
		throw [System.ArgumentException]::new("กรุณาระบุอีเมลหรือเบอร์โทรศัพท์อย่างน้อยหนึ่งช่อง")
	}
	if (-not [string]::IsNullOrWhiteSpace($email)) {
		Assert-Email $email
	}
	[void](Invoke-DatabaseCommand -Query @"
INSERT INTO contact_submissions (name, email, phone, message)
VALUES (@name, @email, @phone, @message);
"@ -Parameters @{ name = $name; email = $email; phone = $phone; message = $message })
}

function Get-AdminContactSubmissions {
	$submissions = Invoke-DatabaseCommand -Query @"
SELECT id, name, email, phone, message, status, created_at AS createdAt
FROM contact_submissions
ORDER BY CASE status WHEN 'new' THEN 0 WHEN 'reviewing' THEN 1 WHEN 'replied' THEN 2 ELSE 3 END,
	created_at DESC, id DESC
LIMIT 500;
"@ -Rows
	return ,$submissions
}

function Save-EmployerSubmission {
	param($Data)

	$company = Get-FieldValue $Data "company" "ชื่อบริษัท/ร้านค้า" 160
	$contact = Get-FieldValue $Data "contact" "ชื่อผู้ติดต่อ" 120
	$email = (Get-FieldValue $Data "email" "อีเมล" 254).ToLowerInvariant()
	$phone = Get-FieldValue $Data "phone" "เบอร์โทรศัพท์" 40 -Optional
	$jobTitle = Get-FieldValue $Data "jobTitle" "ตำแหน่งงาน" 160
	$categoryId = Get-FieldValue $Data "category" "หมวดหมู่งาน" 32
	$location = Get-FieldValue $Data "location" "สถานที่ทำงาน" 200
	$salary = Get-FieldValue $Data "salary" "รายได้โดยประมาณ" 100 -Optional
	$description = Get-FieldValue $Data "description" "รายละเอียดงานและคุณสมบัติ" 5000
	Assert-Category $categoryId
	Assert-Email $email

	[void](Invoke-DatabaseCommand -Query @"
INSERT INTO employer_submissions
	(company_name, contact_name, email, phone, job_title, category_id, location, salary, description)
VALUES
	(@company, @contact, @email, @phone, @jobTitle, @category, @location, @salary, @description);
"@ -Parameters @{
		company = $company
		contact = $contact
		email = $email
		phone = $phone
		jobTitle = $jobTitle
		category = $categoryId
		location = $location
		salary = $salary
		description = $description
	})
}

function Save-CandidateInterest {
	param($Data)

	$name = Get-FieldValue $Data "name" "ชื่อผู้สมัคร" 120
	$email = (Get-FieldValue $Data "email" "อีเมล" 254).ToLowerInvariant()
	$phone = Get-FieldValue $Data "phone" "เบอร์โทรศัพท์" 40 -Optional
	$categoryId = Get-FieldValue $Data "category" "หมวดหมู่งาน" 32
	$jobTitle = Get-FieldValue $Data "jobTitle" "ตำแหน่งงานที่สนใจ" 160
	$location = Get-FieldValue $Data "location" "พื้นที่ทำงาน" 200 -Optional
	$note = Get-FieldValue $Data "note" "รายละเอียดเพิ่มเติม" 2000 -Optional
	Assert-Category $categoryId
	Assert-Email $email

	[void](Invoke-DatabaseCommand -Query @"
INSERT INTO candidate_interests
	(candidate_name, email, phone, category_id, job_title, location, note)
VALUES
	(@name, @email, @phone, @category, @jobTitle, @location, @note);
"@ -Parameters @{
		name = $name
		email = $email
		phone = $phone
		category = $categoryId
		jobTitle = $jobTitle
		location = $location
		note = $note
	})
}

function Handle-ApiRequest {
	param($Context)

	$request = $Context.Request
	$response = $Context.Response
	$path = $request.Url.AbsolutePath
	if ($path.StartsWith("/api/auth/", [System.StringComparison]::Ordinal)) {
		Handle-AuthRequest $Context
		return
	}
	if ($request.HttpMethod -eq "GET" -and $path -eq "/api/health") {
		Write-JsonResponse $response 200 ([pscustomobject]@{ status = "ok" })
		return
	}
	if ($request.HttpMethod -eq "POST" -and $path -eq "/api/contact-submissions") {
		$data = Read-JsonBody $request 16384
		Save-ContactSubmission $data
		Write-JsonResponse $response 201 ([pscustomobject]@{ saved = $true; message = "รับข้อความแล้ว ทีมงานจะติดต่อกลับ" })
		return
	}
	$user = Get-AuthenticatedUser $request
	if ($null -eq $user) {
		Write-JsonResponse $response 401 ([pscustomobject]@{ error = "กรุณาเข้าสู่ระบบก่อนใช้งาน" })
		return
	}
	if ($request.HttpMethod -eq "GET" -and $path -eq "/api/job-records") {
		Write-JsonResponse $response 200 (Get-CandidateJobRecords ([int]$user.id))
		return
	}
	if ($request.HttpMethod -eq "POST" -and $path -eq "/api/job-records") {
		$data = Read-JsonBody $request
		$records = Save-CandidateJobRecord ([int]$user.id) $data
		Write-JsonResponse $response 200 $records
		return
	}
	$submitApplicationMatch = [regex]::Match($path, "^/api/job-records/([0-9]+)/submit$")
	if ($submitApplicationMatch.Success -and $request.HttpMethod -eq "PUT") {
		$data = Read-JsonBody $request
		$records = Submit-CandidateJobApplication ([int]$user.id) ([int]$submitApplicationMatch.Groups[1].Value) $data
		Write-JsonResponse $response 200 $records
		return
	}
	$candidateRecordMatch = [regex]::Match($path, "^/api/job-records/([0-9]+)$")
	if ($candidateRecordMatch.Success -and $request.HttpMethod -eq "DELETE") {
		$deleted = Invoke-DatabaseCommand -Query @"
DELETE FROM candidate_job_records
WHERE id = @recordId AND user_id = @userId
	AND (record_type = 'interest' OR (record_type = 'application' AND status = 'draft'));
"@ -Parameters @{ recordId = [int]$candidateRecordMatch.Groups[1].Value; userId = [int]$user.id }
		if ($deleted -eq 0) {
			Write-JsonResponse $response 409 ([pscustomobject]@{ error = "รายการที่ส่งใบสมัครแล้วไม่สามารถนำออกได้" })
			return
		}
		Write-JsonResponse $response 200 ([pscustomobject]@{ deleted = $true })
		return
	}
	if ($request.HttpMethod -eq "GET" -and $path -eq "/api/profile") {
		Write-JsonResponse $response 200 (Get-CandidateProfile ([int]$user.id))
		return
	}
	if ($request.HttpMethod -eq "PUT" -and $path -eq "/api/profile") {
		$data = Read-JsonBody $request 2097152
		Save-CandidateProfile ([int]$user.id) $data
		Write-JsonResponse $response 200 (Get-CandidateProfile ([int]$user.id))
		return
	}
	if ($request.HttpMethod -eq "POST" -and $path -eq "/api/profile/documents") {
		$data = Read-JsonBody $request 2097152
		Save-CandidateDocument ([int]$user.id) $data
		Write-JsonResponse $response 201 ([pscustomobject]@{ saved = $true })
		return
	}
	$documentMatch = [regex]::Match($path, "^/api/profile/documents/([0-9]+)$")
	if ($documentMatch.Success -and $request.HttpMethod -eq "GET") {
		$document = Get-UserDocument ([int]$user.id) ([int]$documentMatch.Groups[1].Value)
		if ($null -eq $document) {
			Write-JsonResponse $response 404 ([pscustomobject]@{ error = "ไม่พบเอกสารที่ร้องขอ" })
			return
		}
		Write-JsonResponse $response 200 $document
		return
	}
	if ($documentMatch.Success -and $request.HttpMethod -eq "DELETE") {
		$documentId = [int]$documentMatch.Groups[1].Value
		$applications = Invoke-DatabaseCommand -Query "SELECT document_ids_json FROM candidate_job_records WHERE user_id = @userId AND record_type = 'application' AND status <> 'draft';" -Parameters @{
			userId = [int]$user.id
		} -Rows
		foreach ($application in $applications) {
			$attached = @((ConvertFrom-Json -InputObject ([string]$application.document_ids_json)) | ForEach-Object { $_ } | Where-Object { [int]$_.documentId -eq $documentId })
			if ($attached.Count -gt 0) {
				Write-JsonResponse $response 409 ([pscustomobject]@{ error = "เอกสารที่แนบกับใบสมัครแล้วไม่สามารถลบได้" })
				return
			}
		}
		$deleted = Invoke-DatabaseCommand -Query "DELETE FROM user_documents WHERE id = @documentId AND user_id = @userId;" -Parameters @{
			documentId = $documentId
			userId = [int]$user.id
		}
		if ($deleted -eq 0) {
			Write-JsonResponse $response 404 ([pscustomobject]@{ error = "ไม่พบเอกสารที่ร้องขอ" })
			return
		}
		Write-JsonResponse $response 200 ([pscustomobject]@{ deleted = $true })
		return
	}
	if ($path.StartsWith("/api/admin/", [System.StringComparison]::Ordinal)) {
		if (-not (Test-IsAdmin $user)) {
			Write-JsonResponse $response 403 ([pscustomobject]@{ error = "เฉพาะผู้ดูแลระบบเท่านั้นที่เข้าถึงข้อมูลนี้ได้" })
			return
		}
		if ($request.HttpMethod -eq "GET" -and $path -eq "/api/admin/jobs") {
			$jobs = Get-JobCatalog
			$companies = @($jobs | ForEach-Object { $_.company } | Sort-Object -Unique)
			Write-JsonResponse $response 200 ([pscustomobject]@{
				companyCount = $companies.Count
				jobCount = $jobs.Count
				jobs = $jobs
				records = Get-AdminJobRecords
			})
			return
		}
		if ($request.HttpMethod -eq "GET" -and $path -eq "/api/admin/job-records") {
			Write-JsonResponse $response 200 (Get-AdminJobRecords)
			return
		}
		if ($request.HttpMethod -eq "GET" -and $path -eq "/api/admin/contact-submissions") {
			Write-JsonResponse $response 200 (Get-AdminContactSubmissions)
			return
		}
		$contactStatusMatch = [regex]::Match($path, "^/api/admin/contact-submissions/([0-9]+)$")
		if ($contactStatusMatch.Success -and $request.HttpMethod -eq "PUT") {
			$data = Read-JsonBody $request
			$status = Get-FieldValue $data "status" "สถานะ" 24
			if ($status -notin @("new", "reviewing", "replied", "closed")) {
				throw [System.ArgumentException]::new("สถานะข้อความติดต่อไม่ถูกต้อง")
			}
			$updated = Invoke-DatabaseCommand -Query @"
UPDATE contact_submissions SET status = @status, updated_at = CURRENT_TIMESTAMP
WHERE id = @submissionId;
"@ -Parameters @{ status = $status; submissionId = [int]$contactStatusMatch.Groups[1].Value }
			if ($updated -eq 0) {
				Write-JsonResponse $response 404 ([pscustomobject]@{ error = "ไม่พบข้อความติดต่อ" })
				return
			}
			Write-JsonResponse $response 200 (Get-AdminContactSubmissions)
			return
		}
		$jobRequirementsMatch = [regex]::Match($path, "^/api/admin/jobs/([A-Za-z0-9_-]+)/requirements$")
		if ($jobRequirementsMatch.Success -and $request.HttpMethod -eq "PUT") {
			$data = Read-JsonBody $request
			[void](Save-JobDocumentRequirements $jobRequirementsMatch.Groups[1].Value $data)
			Write-JsonResponse $response 200 (Get-JobCatalog)
			return
		}
		$adminJobRecordDocumentMatch = [regex]::Match($path, "^/api/admin/job-records/([0-9]+)/documents/([0-9]+)$")
		if ($adminJobRecordDocumentMatch.Success -and $request.HttpMethod -eq "GET") {
			$record = Invoke-DatabaseCommand -Query "SELECT user_id, document_ids_json FROM candidate_job_records WHERE id = @recordId AND record_type = 'application' AND status <> 'draft' LIMIT 1;" -Parameters @{
				recordId = [int]$adminJobRecordDocumentMatch.Groups[1].Value
			} -Rows
			if ($record.Count -eq 0) {
				Write-JsonResponse $response 404 ([pscustomobject]@{ error = "ไม่พบเอกสารใบสมัคร" })
				return
			}
			$documentId = [int]$adminJobRecordDocumentMatch.Groups[2].Value
			$submitted = @((ConvertFrom-Json -InputObject ([string]$record[0].document_ids_json)) | ForEach-Object { $_ })
			if (@($submitted | Where-Object { [int]$_.documentId -eq $documentId }).Count -eq 0) {
				Write-JsonResponse $response 404 ([pscustomobject]@{ error = "เอกสารนี้ไม่ได้แนบมากับใบสมัคร" })
				return
			}
			$document = Get-UserDocument ([int]$record[0].user_id) $documentId
			if ($null -eq $document) {
				Write-JsonResponse $response 404 ([pscustomobject]@{ error = "ไม่พบเอกสารที่ร้องขอ" })
				return
			}
			Write-JsonResponse $response 200 $document
			return
		}
		$adminJobRecordStatusMatch = [regex]::Match($path, "^/api/admin/job-records/([0-9]+)$")
		if ($adminJobRecordStatusMatch.Success -and $request.HttpMethod -eq "PUT") {
			$data = Read-JsonBody $request
			$status = Get-FieldValue $data "status" "สถานะ" 24
			if ($status -notin @("submitted", "received", "forwarded", "contacted", "interview", "rejected", "hired")) {
				throw [System.ArgumentException]::new("สถานะรายการไม่ถูกต้อง")
			}
			$updated = Invoke-DatabaseCommand -Query @"
UPDATE candidate_job_records SET status = @status, updated_at = CURRENT_TIMESTAMP
WHERE id = @recordId AND record_type = 'application' AND status <> 'draft';
"@ -Parameters @{ status = $status; recordId = [int]$adminJobRecordStatusMatch.Groups[1].Value }
			if ($updated -eq 0) {
				Write-JsonResponse $response 404 ([pscustomobject]@{ error = "ไม่พบใบสมัครที่ส่งแล้ว" })
				return
			}
			Write-JsonResponse $response 200 (Get-AdminJobRecords)
			return
		}
		if ($request.HttpMethod -eq "GET" -and $path -eq "/api/admin/profiles") {
			Write-JsonResponse $response 200 (Get-AdminProfiles)
			return
		}
		$avatarMatch = [regex]::Match($path, "^/api/admin/profiles/([0-9]+)/avatar$")
		if ($avatarMatch.Success -and $request.HttpMethod -eq "GET") {
			$rows = Invoke-DatabaseCommand -Query "SELECT avatar_data FROM user_profiles WHERE user_id = @userId LIMIT 1;" -Parameters @{
				userId = [int]$avatarMatch.Groups[1].Value
			} -Rows
			if ($rows.Count -eq 0 -or [string]::IsNullOrWhiteSpace([string]$rows[0].avatar_data)) {
				Write-JsonResponse $response 404 ([pscustomobject]@{ error = "ไม่พบรูปโปรไฟล์" })
				return
			}
			Write-JsonResponse $response 200 ([pscustomobject]@{ avatar = $rows[0].avatar_data })
			return
		}
		$adminDocumentMatch = [regex]::Match($path, "^/api/admin/profiles/([0-9]+)/documents/([0-9]+)$")
		if ($adminDocumentMatch.Success -and $request.HttpMethod -eq "GET") {
			$document = Get-UserDocument ([int]$adminDocumentMatch.Groups[1].Value) ([int]$adminDocumentMatch.Groups[2].Value)
			if ($null -eq $document) {
				Write-JsonResponse $response 404 ([pscustomobject]@{ error = "ไม่พบเอกสารที่ร้องขอ" })
				return
			}
			Write-JsonResponse $response 200 $document
			return
		}
		Write-JsonResponse $response 404 ([pscustomobject]@{ error = "ไม่พบ API ที่ร้องขอ" })
		return
	}
	if ($request.HttpMethod -eq "GET" -and $path -eq "/api/stats") {
		Write-JsonResponse $response 200 (Get-DashboardStats)
		return
	}
	if ($request.HttpMethod -eq "POST" -and $path -eq "/api/employers") {
		$data = Read-JsonBody $request
		Save-EmployerSubmission $data
		Write-JsonResponse $response 201 ([pscustomobject]@{ saved = $true; message = "บันทึกข้อมูลประกาศงานแล้ว" })
		return
	}
	if ($request.HttpMethod -eq "POST" -and $path -eq "/api/interests") {
		$data = Read-JsonBody $request
		Save-CandidateInterest $data
		Write-JsonResponse $response 201 ([pscustomobject]@{ saved = $true; message = "บันทึกข้อมูลความสนใจแล้ว" })
		return
	}
	Write-JsonResponse $response 404 ([pscustomobject]@{ error = "ไม่พบ API ที่ร้องขอ" })
}

function Get-PublicContactWidgetHtml {
	return @'
<style>
	#ns-contact-launcher{position:fixed;left:18px;right:auto;bottom:18px;z-index:1000;padding:11px 16px;border:0;border-radius:999px;background:#2878e5;color:#fff;box-shadow:0 6px 20px #10182033;font:600 13px "IBM Plex Sans Thai",sans-serif;cursor:pointer}
	#job-chat:not([hidden])~#ns-contact-launcher{display:none}
	#ns-contact-dialog{width:min(440px,calc(100% - 28px));max-height:calc(100% - 32px);padding:0;border:1px solid #e2e7eb;border-radius:10px;color:#131b23;box-shadow:0 18px 60px #10182033;font-family:"IBM Plex Sans Thai",sans-serif}
	#ns-contact-dialog::backdrop{background:#10182088}
	#ns-contact-dialog form{padding:22px}
	#ns-contact-dialog h2{margin:0 0 4px;font-size:19px}
	#ns-contact-dialog p{margin:0 0 14px;color:#75818d;font-size:11px;line-height:1.7}
	#ns-contact-dialog .ns-contact-fields{display:grid;grid-template-columns:1fr 1fr;gap:10px}
	#ns-contact-dialog label{display:grid;gap:4px;font-size:10px;font-weight:600}
	#ns-contact-dialog label.ns-wide{grid-column:1/-1}
	#ns-contact-dialog input,#ns-contact-dialog textarea{width:100%;padding:8px;border:1px solid #dce2e7;border-radius:5px;font:inherit;font-size:11px}
	#ns-contact-dialog textarea{min-height:84px;resize:vertical}
	#ns-contact-dialog .ns-contact-actions{display:flex;justify-content:space-between;align-items:center;gap:8px;margin-top:12px}
	#ns-contact-dialog button{padding:8px 12px;border:0;border-radius:5px;background:#2878e5;color:#fff;font:inherit;font-size:11px;cursor:pointer}
	#ns-contact-dialog button[type=button]{background:#edf1f4;color:#42505d}
	#ns-contact-dialog button:disabled{opacity:.6}
	#ns-contact-dialog .ns-status{min-height:1.5em;margin:10px 0 0;color:#287448;font-size:10px}
	#ns-contact-dialog .ns-status.error{color:#b42318}
	#ns-contact-dialog .ns-channels{display:flex;flex-wrap:wrap;gap:8px;margin-top:12px}
	#ns-contact-dialog .ns-channels a{color:#1768cf;font-size:10px}
	#ns-contact-dialog .ns-contact-hint{margin:9px 0 0;font-size:9px}
	@media(max-width:480px){#ns-contact-launcher{left:12px;right:auto;bottom:12px}#ns-contact-dialog form{padding:17px}}
</style>
<button id="ns-contact-launcher" type="button" aria-haspopup="dialog" aria-controls="ns-contact-dialog">ติดต่อเรา</button>
<dialog id="ns-contact-dialog" aria-labelledby="ns-contact-title">
	<form id="ns-contact-form">
		<h2 id="ns-contact-title">ติดต่อทีม NEXTSTEP</h2>
		<p>ส่งข้อความให้แอดมินตรวจสอบ หรือเลือกติดต่อผ่านช่องทางที่สะดวก ข้อมูลจากฟอร์มจะถูกบันทึกในระบบ</p>
		<div class="ns-contact-fields">
			<label class="ns-wide">ชื่อ<input name="name" maxlength="120" autocomplete="name" required></label>
			<label>อีเมล<input name="email" type="email" maxlength="254" autocomplete="email"></label>
			<label>เบอร์โทรศัพท์<input name="phone" type="tel" maxlength="40" autocomplete="tel"></label>
			<label class="ns-wide">ข้อความ<textarea name="message" maxlength="3000" required></textarea></label>
		</div>
		<p class="ns-contact-hint">กรุณาระบุอีเมลหรือเบอร์โทรศัพท์อย่างน้อยหนึ่งช่อง</p>
		<div class="ns-contact-actions"><button type="submit">ส่งข้อความ</button><button type="button" id="ns-contact-close">ปิด</button></div>
		<p class="ns-status" id="ns-contact-status" role="status" aria-live="polite"></p>
		<div class="ns-channels" aria-label="ช่องทางติดต่อ">
			<a href="mailto:rin123@gmail.com">Gmail: rin123@gmail.com</a>
			<a href="https://www.facebook.com/search/top/?q=nex%20stea" target="_blank" rel="noopener noreferrer">ค้นหา Facebook: nex stea</a>
			<a href="https://line.me/" target="_blank" rel="noopener noreferrer">เปิด LINE แล้วค้นหา: nex stea</a>
		</div>
	</form>
</dialog>
<script>
	(()=>{const dialog=document.querySelector("#ns-contact-dialog"),form=document.querySelector("#ns-contact-form"),status=document.querySelector("#ns-contact-status");
	document.querySelector("#ns-contact-launcher").addEventListener("click",()=>dialog.showModal());
	document.querySelector("#ns-contact-close").addEventListener("click",()=>dialog.close());
	fetch(`http://${location.hostname==="localhost"?"localhost":"127.0.0.1"}:8765/api/auth/session`,{credentials:"include"}).then(response=>response.json()).then(session=>{if(session.isAdmin)document.querySelector("#ns-contact-launcher").hidden=true;}).catch(error=>console.error("ตรวจสอบช่องทางติดต่อไม่สำเร็จ",error));
	dialog.addEventListener("click",event=>{if(event.target===dialog)dialog.close();});
	form.addEventListener("submit",async event=>{event.preventDefault();status.classList.remove("error");status.textContent="กำลังส่ง...";
	try{const values=Object.fromEntries(new FormData(form).entries());if(!String(values.email).trim()&&!String(values.phone).trim())throw new Error("กรุณาระบุอีเมลหรือเบอร์โทรศัพท์อย่างน้อยหนึ่งช่อง");
	const host=location.hostname==="localhost"?"localhost":"127.0.0.1";const response=await fetch(`http://${host}:8765/api/contact-submissions`,{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify(values)});const result=await response.json();if(!response.ok)throw new Error(result.error||"ส่งข้อความไม่สำเร็จ");
	form.reset();status.textContent="ส่งข้อความแล้ว แอดมินได้รับข้อมูลและจะติดต่อกลับ";}catch(error){status.classList.add("error");status.textContent=error.message;}});
	})();
</script>
'@
}

function Handle-StaticRequest {
	param($Context)

	$request = $Context.Request
	$response = $Context.Response
	if ($request.HttpMethod -ne "GET" -and $request.HttpMethod -ne "HEAD") {
		Write-JsonResponse $response 405 ([pscustomobject]@{ error = "ไม่รองรับวิธีเรียกนี้" })
		return
	}

	$relativePath = [System.Uri]::UnescapeDataString($request.Url.AbsolutePath.TrimStart("/"))
	if ([string]::IsNullOrWhiteSpace($relativePath)) {
		$relativePath = "index.html"
	}
	if ($script:StaticPages -notcontains $relativePath) {
		Write-JsonResponse $response 404 ([pscustomobject]@{ error = "ไม่พบหน้าเว็บ" })
		return
	}
	if ($relativePath -eq "profile.html" -or $relativePath -eq "my-profile.html" -or $relativePath -eq "DBTL.html" -or $relativePath -eq "Promax.html") {
		$user = Get-AuthenticatedUser $request
		if ($null -eq $user) {
			$response.RedirectLocation = "/past5.html"
			Write-HttpResponse $response 302 "text/plain; charset=utf-8"
			return
		}
		if (($relativePath -eq "profile.html" -or $relativePath -eq "DBTL.html" -or $relativePath -eq "Promax.html") -and -not (Test-IsAdmin $user)) {
			Write-JsonResponse $response 403 ([pscustomobject]@{ error = "เฉพาะผู้ดูแลระบบเท่านั้นที่เข้าถึงหน้านี้ได้" })
			return
		}
	}

	$filePath = Join-Path $script:Root $relativePath
	if (-not (Test-Path -LiteralPath $filePath -PathType Leaf)) {
		Write-JsonResponse $response 404 ([pscustomobject]@{ error = "ไม่พบหน้าเว็บ" })
		return
	}
	$contentType = if ([System.IO.Path]::GetExtension($relativePath) -eq ".css") { "text/css; charset=utf-8" } else { "text/html; charset=utf-8" }
	$body = [System.IO.File]::ReadAllBytes($filePath)
	if ($request.HttpMethod -eq "HEAD") {
		Write-HttpResponse $response 200 $contentType ([byte[]]@())
		return
	}
	if ($relativePath -notin @("profile.html", "DBTL.html", "Promax.html", "admin-login.html", "reset-password.html", "past 2.html")) {
		$html = [System.Text.Encoding]::UTF8.GetString($body)
		$closeBody = $html.LastIndexOf("</body>", [System.StringComparison]::OrdinalIgnoreCase)
		if ($closeBody -ge 0) {
			$widget = Get-PublicContactWidgetHtml
			$html = $html.Insert($closeBody, $widget)
			$body = [System.Text.Encoding]::UTF8.GetBytes($html)
		}
	}
	Write-HttpResponse $response 200 $contentType $body
}

Import-Module PSSQLite -ErrorAction Stop
Initialize-Database
if ($SetupAdmin) {
	Set-AdminAccount
	return
}

$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add("http://127.0.0.1:$Port/")
$listener.Prefixes.Add("http://localhost:$Port/")
try {
	$listener.Start()
}
catch {
	$listener.Close()
	throw "เริ่มเซิร์ฟเวอร์ไม่ได้ที่ http://127.0.0.1:$Port/ : $($_.Exception.Message)"
}

Write-Output "NEXTSTEP local server: http://127.0.0.1:$Port/"
Write-Output "SQLite database: $script:DatabasePath"
Write-Output "Admin setup/reset: powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -SetupAdmin"
Write-Output "Press Ctrl+C to stop the server."

try {
	while ($listener.IsListening) {
		$context = $listener.GetContext()
		$request = $context.Request
		$origin = $request.Headers["Origin"]
		if ($origin -and $script:AllowedOrigins -notcontains $origin) {
			Write-JsonResponse $context.Response 403 ([pscustomobject]@{ error = "ไม่อนุญาต origin นี้" })
			continue
		}
		if ($origin) {
			$context.Response.Headers["Access-Control-Allow-Origin"] = $origin
			$context.Response.Headers["Access-Control-Allow-Credentials"] = "true"
			$context.Response.Headers["Vary"] = "Origin"
		}
		if ($request.HttpMethod -eq "OPTIONS") {
			$context.Response.Headers["Access-Control-Allow-Methods"] = "GET, POST, PUT, DELETE, OPTIONS"
			$context.Response.Headers["Access-Control-Allow-Headers"] = "Content-Type"
			$context.Response.Headers["Access-Control-Max-Age"] = "600"
			Write-HttpResponse $context.Response 204 "application/json; charset=utf-8"
			continue
		}

		try {
			if ($request.Url.AbsolutePath.StartsWith("/api/", [System.StringComparison]::Ordinal)) {
				Handle-ApiRequest $context
			}
			else {
				Handle-StaticRequest $context
			}
		}
		catch [System.ArgumentException] {
			Write-JsonResponse $context.Response 400 ([pscustomobject]@{ error = $_.Exception.Message })
		}
		catch {
			Write-Output "Request failed ($($request.HttpMethod) $($request.Url.AbsolutePath)): $($_.Exception.Message)"
			if ($context.Response.OutputStream.CanWrite) {
				try {
					Write-JsonResponse $context.Response 500 ([pscustomobject]@{ error = "เกิดข้อผิดพลาดในเซิร์ฟเวอร์ กรุณาลองใหม่" })
				}
				catch {
					$context.Response.Abort()
				}
			}
		}
	}
}
finally {
	if ($listener.IsListening) {
		$listener.Stop()
	}
	$listener.Close()
}
