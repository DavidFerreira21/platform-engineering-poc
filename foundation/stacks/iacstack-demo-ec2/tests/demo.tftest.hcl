mock_provider "aws" {
  override_during = plan

  mock_data "aws_subnet" {
    defaults = {
      id     = "subnet-0123456789abcdef0"
      vpc_id = "vpc-0123456789abcdef0"
    }
  }

  mock_data "aws_ami" {
    defaults = {
      id = "ami-0123456789abcdef0"
    }
  }
}

variables {
  region     = "us-east-1"
  account_id = "111111111111"
  vpc_id     = "vpc-0123456789abcdef0"
  subnet_id  = "subnet-0123456789abcdef0"
  ami_id     = "ami-0123456789abcdef0"
}

run "isolated_instance_and_rule" {
  command = plan

  assert {
    condition = (
      aws_instance.demo.instance_type == "t3.micro" &&
      aws_instance.demo.associate_public_ip_address == false &&
      aws_instance.demo.metadata_options[0].http_tokens == "required" &&
      aws_instance.demo.root_block_device[0].encrypted &&
      aws_instance.demo.root_block_device[0].volume_type == "gp3" &&
      aws_instance.demo.root_block_device[0].delete_on_termination
    )
    error_message = "A EC2 deve manter o perfil isolado, criptografado e com IMDSv2."
  }

  assert {
    condition = (
      aws_vpc_security_group_egress_rule.demo.cidr_ipv4 == "192.0.2.0/24" &&
      aws_vpc_security_group_egress_rule.demo.ip_protocol == "-1" &&
      aws_vpc_security_group_egress_rule.demo.description == "IaC Stack demo: managed egress"
    )
    error_message = "A regra exclusiva deve conservar o destino reservado e a descrição documentada."
  }

  assert {
    condition = (
      aws_instance.demo.tags.IacStackDemo == "iacstack-ec2-demo" &&
      aws_instance.demo.volume_tags.IacStackDemo == "iacstack-ec2-demo" &&
      aws_security_group.demo.tags.IacStackDemo == "iacstack-ec2-demo" &&
      aws_vpc_security_group_egress_rule.demo.tags.IacStackDemo == "iacstack-ec2-demo"
    )
    error_message = "Todos os recursos criados devem receber a tag que isola a autorização da demo."
  }
}

run "reject_mismatched_subnet" {
  command = plan

  variables {
    vpc_id = "vpc-01111111111111111"
  }

  expect_failures = [aws_security_group.demo]
}
