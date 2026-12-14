# Runs without AWS credentials: every call goes to a mocked provider
mock_provider "aws" {
  mock_resource "aws_cloudfront_distribution" {
    override_during = plan
    defaults = {
      arn         = "arn:aws:cloudfront::123456789012:distribution/E2EXAMPLE"
      domain_name = "d111111abcdef8.cloudfront.net"
    }
  }
}

mock_provider "aws" {
  alias = "us_east_1"

  # Known at plan time, so the validation records' for_each can be planned
  mock_resource "aws_acm_certificate" {
    override_during = plan
    defaults = {
      arn = "arn:aws:acm:us-east-1:123456789012:certificate/0f9a6e1c-1234-4c1e-9d5a-000000000000"
      domain_validation_options = [{
        domain_name           = "app.example.com"
        resource_record_name  = "_abc.app.example.com."
        resource_record_type  = "CNAME"
        resource_record_value = "_def.acm-validations.aws."
      }]
    }
  }
}

variables {
  s3_bucket_name         = "app.frontend.example.com"
  website_artifacts_path = "./tests/fixtures/dist"
  domain_to_certificate  = "app.example.com"
  top_level_domain       = "example.com"
}

run "defaults" {
  command = plan

  assert {
    condition     = aws_s3_object.app-files["index.html"].cache_control == "no-cache"
    error_message = "HTML must be revalidated on every request"
  }

  assert {
    condition     = aws_s3_object.app-files["assets/index-AbC123.js"].cache_control == "public, max-age=31536000, immutable"
    error_message = "Fingerprinted assets are cached for a year"
  }

  assert {
    condition     = aws_s3_object.app-files["favicon.svg"].cache_control == "public, max-age=3600"
    error_message = "Other files get the default Cache-Control"
  }

  assert {
    condition     = aws_s3_object.app-files["index.html"].content_type == "text/html"
    error_message = "Content-Type comes from the extension"
  }

  assert {
    condition     = aws_route53_record.cloudfront_a[0].type == "A" && aws_route53_record.cloudfront_aaaa[0].type == "AAAA"
    error_message = "The domain gets A and AAAA alias records"
  }

  assert {
    condition     = aws_cloudfront_distribution.this.viewer_certificate[0].minimum_protocol_version == "TLSv1.2_2021"
    error_message = "Viewers need TLS 1.2 or later by default"
  }

  assert {
    condition     = aws_s3_bucket_public_access_block.this.restrict_public_buckets && aws_s3_bucket_public_access_block.this.block_public_policy
    error_message = "The bucket must never become public"
  }

  assert {
    condition     = aws_cloudfront_distribution.this.aliases == toset(["app.example.com"]) && !aws_cloudfront_distribution.this.viewer_certificate[0].cloudfront_default_certificate
    error_message = "A domain is served with its own certificate"
  }

  assert {
    condition     = output.website_url == "https://app.example.com"
    error_message = "With a domain the website URL is the domain"
  }
}

# Without a domain: no certificate or DNS; CloudFront's own domain and certificate
run "no_custom_domain" {
  command = plan

  variables {
    domain_to_certificate = null
    top_level_domain      = null
  }

  assert {
    condition = (
      length(aws_acm_certificate.this) == 0 && length(aws_acm_certificate_validation.this) == 0 &&
      length(aws_route53_record.validation) == 0 && length(data.aws_route53_zone.this) == 0 &&
      length(aws_route53_record.cloudfront_a) == 0 && length(aws_route53_record.cloudfront_aaaa) == 0
    )
    error_message = "No domain: no certificate, zone lookup or DNS record"
  }

  assert {
    condition = (
      aws_cloudfront_distribution.this.viewer_certificate[0].cloudfront_default_certificate &&
      aws_cloudfront_distribution.this.viewer_certificate[0].acm_certificate_arn == null &&
      length(aws_cloudfront_distribution.this.aliases) == 0
    )
    error_message = "No domain: CloudFront's default certificate and no aliases"
  }

  assert {
    condition     = output.website_url == "https://d111111abcdef8.cloudfront.net" && output.certificate_arn == null
    error_message = "No domain: the website URL is the distribution's domain"
  }

  assert {
    condition     = length(aws_s3_object.app-files) == 3
    error_message = "Files are still uploaded without a domain"
  }
}

# The caller uploads the files (e.g. the build needs an output of the same apply)
run "no_upload" {
  command = plan

  variables {
    website_artifacts_path = null
  }

  assert {
    condition     = length(aws_s3_object.app-files) == 0
    error_message = "Without website_artifacts_path the module manages no objects"
  }
}

run "domain_needs_its_zone" {
  command = plan

  variables {
    top_level_domain = null
  }

  expect_failures = [var.top_level_domain]
}
