terraform {
  backend "s3" {
    profile      = "platform-hub"
    encrypt      = true
    use_lockfile = true
  }
}
