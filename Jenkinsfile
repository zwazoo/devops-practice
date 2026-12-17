pipeline {
  agent {
    kubernetes {
      yaml """
apiVersion: v1
kind: Pod
metadata:
  labels:
    some-label: jenkins-kaniko
spec:
  serviceAccountName: jenkins-sa
  volumes:
    - name: docker-config
      emptyDir: {}
  containers:
    - name: kaniko
      image: gcr.io/kaniko-project/executor:v1.16.0-debug
      imagePullPolicy: Always
      command:
        - sleep
      args:
        - 99d
      volumeMounts:
        - name: docker-config
          mountPath: /kaniko/.docker
    - name: git
      image: alpine/git
      command:
        - sleep
      args:
        - 99d
    - name: aws-cli
      image: amazon/aws-cli:2.17.0
      command:
        - sleep
      args:
        - 99d
      volumeMounts:
        - name: docker-config
          mountPath: /docker-config
"""
    }
  }

  environment {
    AWS_REGION   = "us-east-1"
    IMAGE_NAME   = "django-app"
    IMAGE_TAG    = "v1.0.${BUILD_NUMBER}"

    INFRA_BRANCH = "lesson-8-9"
    CHART_PATH   = "Project/charts/django-app"

    COMMIT_EMAIL = "jenkins@localhost"
    COMMIT_NAME  = "jenkins"
  }

  stages {
    stage('Resolve ECR Registry') {
      steps {
        container('aws-cli') {
          script {
            def accountId = sh(
              script: 'aws sts get-caller-identity --query Account --output text',
              returnStdout: true
            ).trim()
            env.ECR_REGISTRY = "${accountId}.dkr.ecr.${AWS_REGION}.amazonaws.com"
          }
          sh '''
            TOKEN=$(aws ecr get-login-password --region $AWS_REGION)
            AUTH=$(printf 'AWS:%s' "$TOKEN" | base64 | tr -d '\n')
            printf '{"auths":{"%s":{"auth":"%s"}}}' "$ECR_REGISTRY" "$AUTH" \
              > /docker-config/config.json
          '''
        }
      }
    }

    stage('Build & Push Docker Image') {
      steps {
        container('kaniko') {
          sh '''
            /kaniko/executor \
              --context `pwd`/django \
              --dockerfile `pwd`/django/Dockerfile \
              --destination=$ECR_REGISTRY/$IMAGE_NAME:$IMAGE_TAG \
              --cache=true \
              --cache-repo=$ECR_REGISTRY/$IMAGE_NAME/cache
          '''
        }
      }
    }

    stage('Update Chart Tag in Git') {
      steps {
        container('git') {
          withCredentials([usernamePassword(credentialsId: 'github-token', usernameVariable: 'GIT_USERNAME', passwordVariable: 'GIT_PAT')]) {
            sh '''
              REPO_PATH=$(echo "$GIT_URL" | sed 's|https://github.com/||;s|[.]git$||')

              git clone -b $INFRA_BRANCH \
                https://$GIT_USERNAME:$GIT_PAT@github.com/$REPO_PATH.git infra

              cd infra/$CHART_PATH

              sed -i "s|  repository:.*|  repository: $ECR_REGISTRY/$IMAGE_NAME|" values.yaml
              sed -i "s/tag: .*/tag: $IMAGE_TAG/" values.yaml

              git config user.email "$COMMIT_EMAIL"
              git config user.name "$COMMIT_NAME"

              git add values.yaml
              git commit -m "ci: update image tag to $IMAGE_TAG"
              git push origin $INFRA_BRANCH
            '''
          }
        }
      }
    }
  }
}
