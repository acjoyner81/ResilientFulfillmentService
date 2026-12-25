resource "aws_ecr_repository" "fulfillment" {
  name                 = "resilient-fulfillment"
  image_tag_mutability = "MUTABLE"

  image_scanning_configuration {
    scan_on_push = true
  }
}
