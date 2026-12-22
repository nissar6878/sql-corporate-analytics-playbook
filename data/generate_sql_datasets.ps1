<#
.SYNOPSIS
    Deterministic dataset generator for sql-corporate-analytics-playbook.
    Generates 4 clean B2B CSVs covering:
      - customers.csv     (120 B2B customers across tiers/regions)
      - orders.csv        (2,400 orders across 2024-01-01 to 2026-12-20)
      - ap_invoices.csv   (500 Accounts Payable invoices with embedded fraud anomalies:
                           duplicate invoices, split-PO threshold evasion, round-dollar
                           weekend payments)
      - inventory_sku.csv (80 warehouse SKUs with demand, stock, and lead-time risks)
#>
param(
    [string]$OutputDir = $PSScriptRoot,
    [int]$Seed = 20261223
)

$ErrorActionPreference = 'Stop'
if (-not (Test-Path $OutputDir)) {
    New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null
}

$rng = New-Object System.Random($Seed)
function RInt([int]$min, [int]$max) { return $rng.Next($min, $max) }
function RDbl() { return $rng.NextDouble() }
function Pick($arr) { return $arr[$rng.Next(0, $arr.Length)] }
function Esc([string]$v) {
    if ($null -eq $v) { return '' }
    if ($v.Contains(',') -or $v.Contains('"') -or $v.Contains("`n")) {
        return '"' + $v.Replace('"', '""') + '"'
    }
    return $v
}
function Write-CsvClean($rows, [string]$fileName) {
    $path = Join-Path $OutputDir $fileName
    $headers = $rows[0].PSObject.Properties.Name
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add(($headers -join ','))
    foreach ($r in $rows) {
        $vals = foreach ($h in $headers) { Esc ([string]$r.$h) }
        $lines.Add(($vals -join ','))
    }
    [System.IO.File]::WriteAllLines($path, $lines, (New-Object System.Text.UTF8Encoding($false)))
    Write-Host "Wrote $fileName ($($rows.Count) rows)"
}

$asOf = [datetime]::ParseExact('2026-12-20', 'yyyy-MM-dd', $null)
$regions = @('North America', 'EMEA', 'APAC', 'LATAM')
$tiers = @('Enterprise', 'Mid-Market', 'SMB')
$segments = @('Manufacturing', 'Healthcare', 'Retail', 'Financial Services', 'Technology', 'Logistics')

# 1. customers.csv (120 rows)
$customers = New-Object System.Collections.Generic.List[object]
$startCust = [datetime]::ParseExact('2024-01-01', 'yyyy-MM-dd', $null)
for ($i = 1; $i -le 120; $i++) {
    $signupOffset = RInt 0 900 # spread from 2024-01 to mid-2026
    $signupDate = $startCust.AddDays($signupOffset)
    $tier = if ($i -le 30) { 'Enterprise' } elseif ($i -le 75) { 'Mid-Market' } else { 'SMB' }
    $credit = switch ($tier) { 'Enterprise' { 300000 } 'Mid-Market' { 120000 } 'SMB' { 45000 } }
    $customers.Add([pscustomobject]@{
        customer_id      = 'C-{0:D4}' -f $i
        customer_name    = "Account $i Corp"
        region           = $regions[($i - 1) % 4]
        industry         = Pick $segments
        customer_tier    = $tier
        credit_limit_usd = $credit
        signup_date      = $signupDate.ToString('yyyy-MM-dd')
        is_active        = 1
    })
}

# 2. orders.csv (2,400 rows — realistic repeat patterns for Cohort & RFM)
$orders = New-Object System.Collections.Generic.List[object]
$statuses = @('Completed','Completed','Completed','Completed','Completed','Completed','Completed','Completed','Refunded','Cancelled')
for ($o = 1; $o -le 2400; $o++) {
    $cust = $customers[(RInt 0 $customers.Count)]
    $signup = [datetime]::ParseExact($cust.signup_date, 'yyyy-MM-dd', $null)
    $maxSpan = [math]::Max(1, ($asOf - $signup).Days)

    # Bias some customers to churn early (no recent orders) & VIPs to order repeatedly
    $custNum = [int]($cust.customer_id.Substring(2))
    if ($custNum % 5 -eq 0) {
        # Churned / dormant cohort: only ordered in first 120 days
        $orderDate = $signup.AddDays((RInt 0 ([math]::Min(120, $maxSpan))))
    } else {
        $orderDate = $signup.AddDays((RInt 0 $maxSpan))
    }
    if ($orderDate -gt $asOf) { $orderDate = $asOf }

    $baseAmt = switch ($cust.customer_tier) {
        'Enterprise' { RInt 6500 28000 }
        'Mid-Market' { RInt 2200 9500 }
        'SMB'        { RInt 650 3200 }
    }
    $discPct = [math]::Round((RDbl) * 0.14, 4)
    $netAmt = [math]::Round($baseAmt * (1.0 - $discPct), 2)
    $costAmt = [math]::Round($baseAmt * (0.42 + (RDbl) * 0.18), 2)
    $status = Pick $statuses

    $orders.Add([pscustomobject]@{
        order_id         = 'SO-{0:D6}' -f $o
        customer_id      = $cust.customer_id
        order_date       = $orderDate.ToString('yyyy-MM-dd')
        region           = $cust.region
        order_status     = $status
        gross_amount_usd = [string]::Format('{0:F2}', [double]$baseAmt)
        discount_pct     = [string]::Format('{0:F4}', $discPct)
        net_amount_usd   = [string]::Format('{0:F2}', $netAmt)
        cost_amount_usd  = [string]::Format('{0:F2}', $costAmt)
        channel          = Pick @('Direct Sales','Partner','Online Portal','Inside Sales')
    })
}

# 3. ap_invoices.csv (500 rows with realistic AP fraud/error patterns)
$vendors = 1..40 | ForEach-Object { 'V-{0:D3}' -f $_ }
$approvers = @('EMP-101','EMP-102','EMP-103','EMP-104','EMP-105','EMP-106')
$apInvoices = New-Object System.Collections.Generic.List[object]
$apSeq = 1
$apStart = [datetime]::ParseExact('2025-07-01', 'yyyy-MM-dd', $null)

for ($i = 1; $i -le 470; $i++) {
    $vendor = Pick $vendors
    $invDate = $apStart.AddDays((RInt 0 530))
    # Force weekday for normal invoices
    while ($invDate.DayOfWeek -eq 'Saturday' -or $invDate.DayOfWeek -eq 'Sunday') {
        $invDate = $invDate.AddDays(1)
    }
    if ($invDate -gt $asOf) { $invDate = $asOf.AddDays(-2) }
    $amt = [math]::Round((RInt 450 18500) + ((RInt 1 99) / 100.0), 2)
    $approver = Pick $approvers

    $apInvoices.Add([pscustomobject]@{
        ap_invoice_id  = 'AP-{0:D5}' -f $apSeq
        vendor_id      = $vendor
        invoice_number = "INV-$($invDate.Year)-$apSeq"
        invoice_date   = $invDate.ToString('yyyy-MM-dd')
        amount_usd     = [string]::Format('{0:F2}', $amt)
        approver_id    = $approver
        payment_status = Pick @('Paid','Paid','Paid','Pending')
        po_number      = 'PO-{0:D5}' -f (10000 + $i)
    })
    $apSeq++
}

# Inject 10 exact duplicate AP invoices (same vendor_id + amount_usd + invoice_number)
for ($d = 0; $d -lt 10; $d++) {
    $orig = $apInvoices[$d * 25]
    $origDate = [datetime]::ParseExact($orig.invoice_date, 'yyyy-MM-dd', $null)
    $dupDate = $origDate.AddDays((RInt 1 5))
    if ($dupDate -gt $asOf) { $dupDate = $asOf }
    $apInvoices.Add([pscustomobject]@{
        ap_invoice_id  = 'AP-{0:D5}' -f $apSeq
        vendor_id      = $orig.vendor_id
        invoice_number = $orig.invoice_number
        invoice_date   = $dupDate.ToString('yyyy-MM-dd')
        amount_usd     = $orig.amount_usd
        approver_id    = Pick $approvers
        payment_status = 'Paid'
        po_number      = $orig.po_number
    })
    $apSeq++
}

# Inject 6 pairs (12 invoices) of split-PO threshold evasion ($9,500–$9,950 same vendor, same day/next day)
for ($s = 1; $s -le 6; $s++) {
    $v = 'V-{0:D3}' -f (30 + $s)
    $dt = [datetime]::ParseExact('2026-08-10', 'yyyy-MM-dd', $null).AddDays($s * 14)
    $emp = $approvers[($s % $approvers.Length)]
    foreach ($offset in 0, 1) {
        $amt = [math]::Round(9520 + (RInt 0 430) + ((RInt 1 95) / 100.0), 2)
        $apInvoices.Add([pscustomobject]@{
            ap_invoice_id  = 'AP-{0:D5}' -f $apSeq
            vendor_id      = $v
            invoice_number = "SPL-$s-$offset"
            invoice_date   = $dt.AddDays($offset).ToString('yyyy-MM-dd')
            amount_usd     = [string]::Format('{0:F2}', $amt)
            approver_id    = $emp
            payment_status = 'Paid'
            po_number      = "PO-SPL-$s-$offset"
        })
        $apSeq++
    }
}

# Inject 8 suspicious round-dollar weekend invoices (>= $5,000, divisible by 1000)
$weekendBase = [datetime]::ParseExact('2026-03-07', 'yyyy-MM-dd', $null) # Saturday
for ($w = 0; $w -lt 8; $w++) {
    $wDate = $weekendBase.AddDays($w * 28)
    $wAmt = (RInt 5 16) * 1000.00
    $apInvoices.Add([pscustomobject]@{
        ap_invoice_id  = 'AP-{0:D5}' -f $apSeq
        vendor_id      = 'V-{0:D3}' -f (1 + $w * 3)
        invoice_number = "WKD-2026-$w"
        invoice_date   = $wDate.ToString('yyyy-MM-dd')
        amount_usd     = [string]::Format('{0:F2}', $wAmt)
        approver_id    = Pick $approvers
        payment_status = 'Paid'
        po_number      = "PO-WKD-$w"
    })
    $apSeq++
}

# 4. inventory_sku.csv (80 rows — stockout & dead-stock optimization)
$categories = @('Electronics','Industrial','Packaging','IT Hardware','Safety Gear','Consumables')
$inventory = New-Object System.Collections.Generic.List[object]
for ($k = 1; $k -le 80; $k++) {
    $unitCost = [math]::Round((RInt 12 480) + 0.0, 2)
    $avgDaily = [math]::Round((RInt 1 35) * 0.75 + 0.5, 2)
    $leadDays = RInt 5 28
    $safety = [math]::Ceiling($avgDaily * 4)
    $lastSaleOffset = if ($k % 9 -eq 0) { RInt 125 240 } else { RInt 0 25 } # Dead stock every 9th SKU
    $onHand = if ($k % 7 -eq 0) { RInt 0 ([math]::Max(1, [int]($avgDaily * 3))) } elseif ($k % 9 -eq 0) { RInt 180 650 } else { RInt 40 320 }
    $lastSaleDate = $asOf.AddDays(-$lastSaleOffset).ToString('yyyy-MM-dd')
    $inventory.Add([pscustomobject]@{
        sku_id              = 'SKU-{0:D3}' -f $k
        sku_name            = "Item $k"
        category            = Pick $categories
        warehouse           = Pick @('WH-North','WH-Central','WH-West','WH-South')
        unit_cost_usd       = [string]::Format('{0:F2}', $unitCost)
        qty_on_hand         = $onHand
        avg_daily_demand    = [string]::Format('{0:F2}', $avgDaily)
        lead_time_days      = $leadDays
        safety_stock_qty    = $safety
        last_sale_date      = $lastSaleDate
    })
}

Write-CsvClean $customers 'customers.csv'
Write-CsvClean $orders 'orders.csv'
Write-CsvClean $apInvoices 'ap_invoices.csv'
Write-CsvClean $inventory 'inventory_sku.csv'
