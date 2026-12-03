variable "player_platform_url" {
  type        = string
  description = "HTTPS URL of the player API, including its Passenger mount path."
  default     = "https://brokenveilprotocol.fr/player-api"
}

variable "player_platform_scope" {
  type    = string
  default = "bvp-production"
}

variable "player_platform_secret_arns" {
  type        = map(string)
  description = "SSM SecureString ARNs only. Never put secret values in Terraform."
  default = {
    SIGNALING_INTERNAL_TOKEN = "arn:aws:ssm:eu-west-3:812607972480:parameter/broken-veil/signaling/platform-token"
    SIGNALING_ADMIN_TOKEN    = "arn:aws:ssm:eu-west-3:812607972480:parameter/broken-veil/signaling/admin-token"
    DIAGNOSTICS_SERVER_TOKEN = "arn:aws:ssm:eu-west-3:812607972480:parameter/broken-veil/signaling/diagnostics-token"
  }
}

resource "aws_iam_role_policy" "player_platform_secrets" {
  name = "bvp-player-platform-parameters"
  role = aws_iam_role.task_execution_role.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["ssm:GetParameters"]
      Resource = values(var.player_platform_secret_arns)
    }]
  })
}
