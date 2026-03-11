########################################
# VPC
########################################

module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "5.1.2"

  name = "hamza-vpc"
  cidr = "10.0.0.0/16"

  azs = [
    "eu-north-1a",
    "eu-north-1b"
  ]

  private_subnets = [
    "10.0.1.0/24",
    "10.0.2.0/24"
  ]

  public_subnets = [
    "10.0.101.0/24",
    "10.0.102.0/24"
  ]

  enable_nat_gateway = true
  single_nat_gateway = true

  tags = {
    Environment = "dev"
    Terraform   = "true"
  }
}

########################################
# EKS
########################################
module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "20.8.4"

  cluster_name    = "hamza-cluster"
  cluster_version = "1.29"

  vpc_id     = module.vpc.vpc_id
  subnet_ids = module.vpc.private_subnets

  cluster_endpoint_public_access = true

  enable_irsa = true

  eks_managed_node_groups = {
    default = {
      instance_types = ["t3.small"]

      min_size     = 1
      max_size     = 2
      desired_size = 1
    }
  }

  access_entries = {
    terraform_admin = {
      principal_arn = "arn:aws:iam::838829464188:role/EC2-Terraform-Admin-Role"

      policy_associations = {
        admin = {
          policy_arn = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"

          access_scope = {
            type = "cluster"
          }
        }
      }
    }
  }

  tags = {
    Environment = "dev"
    Terraform   = "true"
  }
}
########################################
# ECR REPOSITORIES
########################################

resource "aws_ecr_repository" "backend" {
  name = "hamza-backend"

  image_scanning_configuration {
    scan_on_push = true
  }
}

resource "aws_ecr_repository" "frontend" {
  name = "hamza-frontend"

  image_scanning_configuration {
    scan_on_push = true
  }
}

########################################
# GET EKS CLUSTER DATA
########################################
data "aws_eks_cluster" "this" {
  name       = module.eks.cluster_name
  depends_on = [module.eks]
}

data "aws_eks_cluster_auth" "this" {
  name       = module.eks.cluster_name
  depends_on = [module.eks]
}

########################################
# KUBERNETES PROVIDER
########################################

provider "kubernetes" {

  host = data.aws_eks_cluster.this.endpoint

  cluster_ca_certificate = base64decode(
    data.aws_eks_cluster.this.certificate_authority[0].data
  )

  token = data.aws_eks_cluster_auth.this.token
}

########################################
# BACKEND DEPLOYMENT
########################################

resource "kubernetes_deployment_v1" "backend" {

  depends_on = [module.eks]

  metadata {
    name = "backend"

    labels = {
      app = "backend"
    }
  }

  spec {

    replicas = 1

    selector {
      match_labels = {
        app = "backend"
      }
    }

    template {

      metadata {
        labels = {
          app = "backend"
        }
      }

      spec {

        container {

          name  = "backend"
          image = "nginx"

          port {
            container_port = 3000
          }
        }

      }
    }
  }
}

########################################
# BACKEND SERVICE (CLUSTER INTERNAL)
########################################

resource "kubernetes_service_v1" "backend" {

  metadata {
    name = "backend-service"
  }

  spec {

    selector = {
      app = "backend"
    }

    port {
      port        = 3000
      target_port = 3000
    }

    type = "ClusterIP"
  }
}

########################################
# FRONTEND DEPLOYMENT
########################################

resource "kubernetes_deployment_v1" "frontend" {

  depends_on = [module.eks]

  metadata {
    name = "frontend"

    labels = {
      app = "frontend"
    }
  }

  spec {

    replicas = 1

    selector {
      match_labels = {
        app = "frontend"
      }
    }

    template {

      metadata {
        labels = {
          app = "frontend"
        }
      }

      spec {

        container {

          name  = "frontend"
          image = "nginx"

          port {
            container_port = 80
          }

        }

      }
    }
  }
}

########################################
# FRONTEND LOAD BALANCER
########################################

resource "kubernetes_service_v1" "frontend" {

  metadata {
    name = "frontend-service"
  }

  spec {

    selector = {
      app = "frontend"
    }

    port {
      port        = 80
      target_port = 80
    }

    type = "LoadBalancer"
  }
}
