# Import blocks adopt the resources that already exist in the AWS account.
# Filled in from `aws ...` discovery commands (see README).
#
# Only import what this configuration manages. Resources created outside
# (IAM role/profile nexabank-lab-ec2) are referenced by name, not managed.

import {
  to = aws_vpc.lab
  id = "vpc-0da90946f5ab8c1f0"
}

import {
  to = aws_security_group.app
  id = "sg-00b15894ec0467527"
}

import {
  to = aws_security_group.rds
  id = "sg-0c58e7844dff2efe7"
}

import {
  to = aws_db_subnet_group.lab
  id = "lab-private"
}

import {
  to = aws_db_instance.fulfillment
  id = "fulfillment"
}

import {
  to = aws_instance.app
  id = "i-0c151437909ac45e2"
}

# TODO: discover and add the rest (the README has the exact commands):
# import { to = aws_subnet.public[0] id = "subnet-..." }
# import { to = aws_subnet.public[1] id = "subnet-..." }
# import { to = aws_subnet.private[0] id = "subnet-..." }
# import { to = aws_subnet.private[1] id = "subnet-..." }
# import { to = aws_internet_gateway.lab id = "igw-..." }
# import { to = aws_route_table.public id = "rtb-..." }
# import { to = aws_route_table.private id = "rtb-..." }
# import { to = aws_ecr_repository.fulfillment id = "resilient-fulfillment" }
