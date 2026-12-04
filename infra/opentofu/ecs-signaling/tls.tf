variable "signaling_tls_domain" {
  description = "Public DNS name used by release clients (CNAME to the NLB)."
  type        = string
  default     = "signaling.brokenveilprotocol.fr"
}

resource "aws_acm_certificate" "signaling" {
  domain_name       = var.signaling_tls_domain
  validation_method = "DNS"
  tags              = { Name = "bvp-signaling-tls" }

  lifecycle {
    create_before_destroy = true
  }
}

# The DNS validation CNAME is managed in the o2switch zone and must be retained
# for ACM automatic renewal. Never put cPanel credentials in this stack.
resource "aws_acm_certificate_validation" "signaling" {
  certificate_arn = aws_acm_certificate.signaling.arn
  validation_record_fqdns = [
    for record in aws_acm_certificate.signaling.domain_validation_options : record.resource_record_name
  ]
}

resource "aws_lb_listener" "tls" {
  load_balancer_arn = aws_lb.this.arn
  port              = 443
  protocol          = "TLS"
  certificate_arn   = aws_acm_certificate_validation.signaling.certificate_arn
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  alpn_policy       = "HTTP1Only"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.this.arn
  }
}
