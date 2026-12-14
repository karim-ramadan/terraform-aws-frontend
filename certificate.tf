# Only with a custom domain: without one CloudFront serves its *.cloudfront.net domain
# with its default certificate
locals {
  custom_domain = var.domain_to_certificate != null
}

# CloudFront only accepts certificates issued in us-east-1
resource "aws_acm_certificate" "this" {
  count             = local.custom_domain ? 1 : 0
  provider          = aws.us_east_1
  domain_name       = var.domain_to_certificate
  validation_method = "DNS"
}

# v1.1.0 and earlier always created these; the domain is now optional
moved {
  from = aws_acm_certificate.this
  to   = aws_acm_certificate.this[0]
}

data "aws_route53_zone" "this" {
  count        = local.custom_domain ? 1 : 0
  name         = var.top_level_domain
  private_zone = false
}

resource "aws_route53_record" "validation" {
  for_each = !local.custom_domain ? {} : {
    for dvo in aws_acm_certificate.this[0].domain_validation_options : dvo.domain_name => {
      name   = dvo.resource_record_name
      record = dvo.resource_record_value
      type   = dvo.resource_record_type
    }
  }

  allow_overwrite = true
  name            = each.value.name
  records         = [each.value.record]
  ttl             = 60
  type            = each.value.type
  zone_id         = data.aws_route53_zone.this[0].zone_id
}

resource "aws_acm_certificate_validation" "this" {
  count                   = local.custom_domain ? 1 : 0
  provider                = aws.us_east_1
  certificate_arn         = aws_acm_certificate.this[0].arn
  validation_record_fqdns = [for record in aws_route53_record.validation : record.fqdn]
}

moved {
  from = aws_acm_certificate_validation.this
  to   = aws_acm_certificate_validation.this[0]
}
