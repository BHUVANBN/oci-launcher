# oci-launcher

Every 5 minutes (two rounds per run), GitHub Actions tries to create one Always Free Oracle Cloud VM
(A1 2/12, then A1 1/6, then E2.1.Micro) and attaches a reserved IP. When a launch
succeeds it opens an issue and switches itself off. Never creates a second VM.

All account values are GitHub secrets. The Oracle user it runs as can only manage
instances and public IPs.
