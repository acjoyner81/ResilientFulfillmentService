terraform {
  required_version = ">= 1.6"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  # Phase 1 keeps local state (terraform.tfstate, gitignored).
  # When the stack is stable, move it to S3 + a lock table:
  #
  # backend "s3" {
  #   bucket       = "acjoyner-tfstate"
  #   key          = "resilient-fulfillment/lab.tfstate"
  #   region       = "us-east-1"
  #   use_lockfile = true
  # }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project   = "resilient-fulfillment"
      ManagedBy = "terraform"
    }
  }
}
