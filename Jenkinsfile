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
                    env.BUILD_TIME = sh(script: 'date -u +"%Y-%m-%dT%H:%M:%SZ"', returnStdout: true).trim()
                }
                echo "Building images for ${env.DOCKER_USER} with Git SHA tag: ${env.IMAGE_TAG}"
                sh '''
                    docker build \
                        --build-arg GIT_SHA="$IMAGE_TAG" \
                        --build-arg BUILD_TIME="$BUILD_TIME" \
                        --build-arg GITHUB_USER="$GITHUB_USER" \
                        -t "$DOCKER_USER/beacon-api:$IMAGE_TAG" \
                        -t "$DOCKER_USER/beacon-api:latest" \
                        ./services/api

                    docker build \
                        -t "$DOCKER_USER/beacon-worker:$IMAGE_TAG" \
                        -t "$DOCKER_USER/beacon-worker:latest" \
                        ./services/worker

                    docker build \
                        -t "$DOCKER_USER/beacon-frontend:$IMAGE_TAG" \
                        -t "$DOCKER_USER/beacon-frontend:latest" \
                        ./services/frontend
                '''
            }
        }

        stage('Image Scan') {
            steps {
                sh '''
                    trivy image --no-progress --severity HIGH,CRITICAL --exit-code 1 "$DOCKER_USER/beacon-api:$IMAGE_TAG"
                    trivy image --no-progress --severity HIGH,CRITICAL --exit-code 1 "$DOCKER_USER/beacon-worker:$IMAGE_TAG"
                    trivy image --no-progress --severity HIGH,CRITICAL --exit-code 1 "$DOCKER_USER/beacon-frontend:$IMAGE_TAG"
                '''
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
        stage('Deploy') {
            steps {
                withCredentials([string(credentialsId: 'vm-host', variable: 'VM_HOST')]) {
                    sshagent(['vm-ssh-key']) {
                        sh '''
                            DEPLOY_TAG=$(git rev-parse --short=7 HEAD)
                            ssh -o StrictHostKeyChecking=no yash@${VM_HOST} "bash ~/orbit-beacon-prod/deploy.sh ${DEPLOY_TAG}"
                        '''
                    }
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
