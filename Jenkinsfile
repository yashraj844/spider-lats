pipeline {
    agent any

    options {
        timeout(time: 15, unit: 'MINUTES')
        buildDiscarder(logRotator(numToKeepStr: '10'))
        disableConcurrentBuilds()
    }

    environment {
        DOCKER_USER = 'imyash006'
        GITHUB_USER = 'yashraj844'
    }

    stages {
        stage('Lint') {
            steps {
                sh 'npm --prefix services/api run lint'
                sh 'npm --prefix services/worker run lint'
                sh 'npm --prefix services/frontend run lint'
            }
        }

        stage('Test') {
            steps {
                sh 'npm --prefix services/api test'
                sh 'npm --prefix services/worker test'
                sh 'npm --prefix services/frontend test'
            }
        }
        stage('Secret Scan') {
            steps {
                sh 'gitleaks git -v --redact .'
            }
        }

        stage('Build Images') {
            steps {
                script {
                    env.IMAGE_TAG = sh(script: 'git rev-parse --short HEAD', returnStdout: true).trim()
                }
                echo "Building images with Git SHA tag: ${env.IMAGE_TAG}"
                sh "docker build -t beacon-api:${env.IMAGE_TAG} -t beacon-api:latest ./services/api"
                sh "docker build -t beacon-worker:${env.IMAGE_TAG} -t beacon-worker:latest ./services/worker"
                sh "docker build -t beacon-frontend:${env.IMAGE_TAG} -t beacon-frontend:latest ./services/frontend"
            }
        }

        stage('Image Scan') {
            steps {
                sh "trivy image --no-progress --severity HIGH,CRITICAL --exit-code 1 beacon-api:${env.IMAGE_TAG}"
                sh "trivy image --no-progress --severity HIGH,CRITICAL --exit-code 1 beacon-worker:${env.IMAGE_TAG}"
                sh "trivy image --no-progress --severity HIGH,CRITICAL --exit-code 1 beacon-frontend:${env.IMAGE_TAG}"
            }
        }
        stage('Push Images') {
            steps {
                withCredentials([usernamePassword(
                    credentialsId: 'dockerhub-creds',
                    usernameVariable: 'DH_USER',
                    passwordVariable: 'DH_PASS'
                )]) {
                    sh '''
                        echo "$DH_PASS" | docker login -u "$DH_USER" --password-stdin

                        docker push "$DOCKER_USER/beacon-api:$IMAGE_TAG"
                        docker push "$DOCKER_USER/beacon-api:latest"

                        docker push "$DOCKER_USER/beacon-worker:$IMAGE_TAG"
                        docker push "$DOCKER_USER/beacon-worker:latest"

                        docker push "$DOCKER_USER/beacon-frontend:$IMAGE_TAG"
                        docker push "$DOCKER_USER/beacon-frontend:latest"
                    '''
                }
            }
        }
    }

    post {
        always {
            sh 'docker logout || true'
            sh 'docker image prune -f || true'
        }
    
    }
}
