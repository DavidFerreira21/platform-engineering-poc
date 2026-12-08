terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 6.24, < 7.0"
    }
  }

  backend "s3" {}
}

provider "aws" {
  region              = var.region
  allowed_account_ids = [var.account_id]
  profile             = var.execution_profile

  dynamic "assume_role" {
    for_each = var.execution_profile == null && var.execution_role_arn != null ? [var.execution_role_arn] : []
    content {
      role_arn = assume_role.value
    }
  }
}

locals {
  name = "iacstack-ec2-demo"
  tags = {
    IacStackDemo = local.name
  }
}

data "aws_subnet" "target" {
  id = var.subnet_id
}

data "aws_ami" "target" {
  owners = ["amazon"]

  filter {
    name   = "image-id"
    values = [var.ami_id]
  }

  filter {
    name   = "name"
    values = ["al2023-ami-*"]
  }

  filter {
    name   = "architecture"
    values = ["x86_64"]
  }

  filter {
    name   = "root-device-type"
    values = ["ebs"]
  }

  filter {
    name   = "state"
    values = ["available"]
  }
}

resource "aws_security_group" "demo" {
  name        = local.name
  description = "Isolated security group for the IaC Stack EC2 demo"
  vpc_id      = var.vpc_id
  tags        = local.tags

  lifecycle {
    precondition {
      condition     = data.aws_subnet.target.vpc_id == var.vpc_id
      error_message = "A subnet da demo deve pertencer à VPC informada."
    }
  }
}

resource "aws_vpc_security_group_egress_rule" "demo" {
  security_group_id = aws_security_group.demo.id
  cidr_ipv4         = "192.0.2.0/24"
  ip_protocol       = "-1"
  description       = "IaC Stack demo: managed egress"
  tags              = local.tags
}

resource "aws_instance" "demo" {
  ami                         = data.aws_ami.target.id
  instance_type               = "t3.micro"
  subnet_id                   = data.aws_subnet.target.id
  vpc_security_group_ids      = [aws_security_group.demo.id]
  associate_public_ip_address = false
  tags                        = local.tags
  volume_tags                 = local.tags

  credit_specification {
    cpu_credits = "standard"
  }

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
    instance_metadata_tags      = "disabled"
  }

  root_block_device {
    encrypted             = true
    volume_type           = "gp3"
    delete_on_termination = true
  }
}
