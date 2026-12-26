# ==============================================================================
# Domain names
# ==============================================================================

variable "dns_zone" {
  description = "AD DNS domain"
  type        = string
  default     = "mcloud.mikecloud.com"
}

variable "realm" {
  description = "Kerberos realm: the DNS domain in upper case"
  type        = string
  default     = "MCLOUD.MIKECLOUD.COM"
}

variable "netbios" {
  description = "NetBIOS short name of the domain"
  type        = string
  default     = "MCLOUD"
}

variable "user_base_dn" {
  description = "Where the lab's users go in LDAP"
  type        = string
  default     = "CN=Users,DC=mcloud,DC=mikecloud,DC=com"
}
