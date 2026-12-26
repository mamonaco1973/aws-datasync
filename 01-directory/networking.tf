# ==============================================================================
# Network
#
# The gateway and the agent sit in the public subnet but accept nothing from
# the internet, apart from the agent's one activation request. The domain
# controller is private and goes out through NAT.
# ==============================================================================

resource "aws_vpc" "lab" {
  cidr_block           = "10.0.0.0/24"
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = "datasync-vpc" }
}

resource "aws_internet_gateway" "lab" {
  vpc_id = aws_vpc.lab.id
  tags   = { Name = "datasync-igw" }
}

resource "aws_subnet" "vm" {
  vpc_id                  = aws_vpc.lab.id
  cidr_block              = "10.0.0.64/26"
  map_public_ip_on_launch = true
  availability_zone_id    = "use1-az6"
  tags                    = { Name = "datasync-vm-subnet" }
}

resource "aws_subnet" "ad" {
  vpc_id               = aws_vpc.lab.id
  cidr_block           = "10.0.0.0/26"
  availability_zone_id = "use1-az4"
  tags                 = { Name = "datasync-ad-subnet" }
}

resource "aws_eip" "nat" {
  domain = "vpc"
  tags   = { Name = "datasync-nat-eip" }
}

resource "aws_nat_gateway" "lab" {
  subnet_id     = aws_subnet.vm.id
  allocation_id = aws_eip.nat.id
  tags          = { Name = "datasync-nat" }
  depends_on    = [aws_internet_gateway.lab]
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.lab.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.lab.id
  }
  tags = { Name = "datasync-public-rt" }
}

resource "aws_route_table" "private" {
  vpc_id = aws_vpc.lab.id
  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.lab.id
  }
  tags = { Name = "datasync-private-rt" }
}

resource "aws_route_table_association" "vm" {
  subnet_id      = aws_subnet.vm.id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table_association" "ad" {
  subnet_id      = aws_subnet.ad.id
  route_table_id = aws_route_table.private.id
}
