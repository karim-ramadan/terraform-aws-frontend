# Terraform AWS Static Frontend Module

This Terraform module deploys a static website (SPA builds from React, Angular, Vue, Vite, …) on AWS using a private S3 bucket served through CloudFront, optionally on a custom domain with automatic SSL certificate management.

## Features

- Creates a private S3 bucket (public access blocked) and uploads the built website files with the correct `Content-Type` and `Cache-Control` (or leaves the upload to you).
- Serves the bucket through CloudFront using Origin Access Control, with compression, TLS 1.2+ and security headers.
- Caching that is safe for SPAs: `.html` is revalidated on every request, fingerprinted `assets/` are cached for a year, everything else for an hour.
- Optional custom domain: issues and DNS-validates an ACM certificate in `us-east-1` (required by CloudFront) and creates Route53 `A` and `AAAA` alias records pointing the domain to the distribution (works on a zone apex too). Without one the site is served on `https://<distribution>.cloudfront.net`.
- Optional SPA fallback: 403 errors return `/index.html` so client-side routing works.

## Usage

CloudFront certificates must live in `us-east-1`, so the module needs an extra provider aliased as `aws.us_east_1`:

```hcl
provider "aws" {
  region = "eu-south-1"
}

provider "aws" {
  alias  = "us_east_1"
  region = "us-east-1"
}

module "frontend" {
  source = "github.com/karim-ramadan/terraform-aws-frontend?ref=v1.2.0"

  providers = {
    aws           = aws
    aws.us_east_1 = aws.us_east_1
  }

  s3_bucket_name         = "app.frontend.example.com"
  website_artifacts_path = "${path.root}/../dist"
  domain_to_certificate  = "app.example.com"
  top_level_domain       = "example.com"
}
```

### Without a custom domain

Leave `domain_to_certificate` and `top_level_domain` unset (or `null`): no certificate or DNS
record is created, CloudFront serves its own `*.cloudfront.net` domain with its default
certificate, and `website_url` is `https://<distribution>.cloudfront.net`. The aws.us_east_1
provider is still required (it is simply unused). Setting a domain later adds the certificate,
records and alias in place; the distribution and its `cloudfront.net` domain stay.

### Uploading the files yourself

Leave `website_artifacts_path` unset (or `null`) and the module manages no objects: it creates the
bucket and the distribution, and you upload the build, e.g. when the build needs an output of the
same apply (an API URL) or a site URL the build must know. Match the module's caching:

```bash
aws s3 sync dist/assets "s3://$BUCKET/assets" --cache-control "public, max-age=31536000, immutable" # fingerprinted
aws s3 sync dist "s3://$BUCKET" --exclude "assets/*" --exclude "*.html" --cache-control "public, max-age=3600"
aws s3 sync dist "s3://$BUCKET" --exclude "*" --include "*.html" --cache-control "no-cache"
aws s3 sync dist "s3://$BUCKET" --delete --size-only                                              # removes stale files only
```

Switching an existing deployment from `website_artifacts_path` to `null` deletes the objects
Terraform uploaded; upload again right after that apply.

### Invalidation

HTML is revalidated, but edge locations may still hold other unfingerprinted files for up to `default_cache_control`. Invalidate after each deploy with the `cloudfront_distribution_id` output:

```bash
aws cloudfront create-invalidation --distribution-id "$(terraform output -raw cloudfront_distribution_id)" --paths "/*"
```

## Inputs

| Name | Type | Default | Description |
|------|------|---------|-------------|
| `s3_bucket_name` | `string` | n/a | Name of the S3 bucket that hosts the website files. |
| `website_artifacts_path` | `string` | `null` | Local path to the built website (e.g. `dist/`) uploaded to the bucket. `null`: you upload the files. |
| `domain_to_certificate` | `string` | `null` | The domain name the website is served on; an SSL certificate is issued for it. `null`: the `cloudfront.net` domain only. |
| `top_level_domain` | `string` | `null` | The Route53 hosted zone (TLD) associated with `domain_to_certificate` (required with it). |
| `price_class` | `string` | `"PriceClass_100"` | CloudFront price class. |
| `cache_policy_id` | `string` | `"658327ea-f89d-4fab-a63d-7e88639e58f6"` | Cache policy for the default behavior (managed `CachingOptimized`, honours `Cache-Control`). |
| `response_headers_policy_id` | `string` | `"67f7725c-6f97-4210-82d7-5512b31e9d03"` | Response headers policy (managed `SecurityHeadersPolicy`); `null` disables it. |
| `minimum_protocol_version` | `string` | `"TLSv1.2_2021"` | Minimum TLS version for viewers (custom domain only; CloudFront fixes it for `cloudfront.net`). |
| `spa_fallback` | `bool` | `true` | Serve `/index.html` with status 200 on 403 errors. |
| `html_cache_control` | `string` | `"no-cache"` | `Cache-Control` of `.html` files. |
| `immutable_path_prefixes` | `list(string)` | `["assets/"]` | Prefixes of fingerprinted files, cached for a year. |
| `default_cache_control` | `string` | `"public, max-age=3600"` | `Cache-Control` of every other file. |

## Outputs

| Name | Description |
|------|-------------|
| `website_domain_name` | Domain name of the CloudFront distribution (`*.cloudfront.net`). |
| `website_url` | `https://` URL of the site: the custom domain, or the `cloudfront.net` domain without one. |
| `cloudfront_distribution_id` | ID of the CloudFront distribution. |
| `cloudfront_distribution_arn` | ARN of the CloudFront distribution. |
| `s3_bucket_name` | Name of the S3 bucket hosting the website. |
| `certificate_arn` | ARN of the ACM certificate (`null` without a custom domain). |

## Requirements

- Terraform >= 1.3 (>= 1.9 to run the tests)
- AWS Provider >= 5.31.0
- With a custom domain: a public Route53 hosted zone for `top_level_domain`

## Development

```bash
./scripts/validate.sh   # fmt, validate through examples/ and terraform test with a mocked provider
```

See [CHANGELOG.md](CHANGELOG.md) for what changes when upgrading.

## License

This module is licensed under the MIT License.
