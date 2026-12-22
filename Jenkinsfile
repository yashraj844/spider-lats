pipeline {
    agent any

    options {
        timeout(time: 15, unit: 'MINUTES')
        buildDiscarder(logRotator(numToKeepStr: '100'))
        disableConcurrentBuilds()
    }

    triggers {
        githubPush()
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

        stage('Deployment checks') {
            steps {
                sh 'bash -n deploy/deploy.sh && bash -n deploy/beacon-switch && bash -n deploy/jenkins-command'
                sh 'if command -v jq >/dev/null; then bash tests/deploy.sh; else echo "jq unavailable, run deployment simulations locally"; fi'
            }
        }
        stage('Build Images') {
            steps {
                script {
                    env.IMAGE_TAG = sh(script: 'git rev-parse --short=7 HEAD', returnStdout: true).trim()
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
                        set +x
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
                withCredentials([
                    string(credentialsId: 'azure-vm-host', variable: 'VM_HOST'),
                    file(credentialsId: 'vm-known-hosts', variable: 'KNOWN_HOSTS')
                ]) {
                    sshagent(['vm-ssh-key']) {
                        sh '''
                            ssh -o BatchMode=yes -o ConnectTimeout=10 -o StrictHostKeyChecking=yes -o UserKnownHostsFile="$KNOWN_HOSTS" "azureuser@$VM_HOST" "beacon-deploy $IMAGE_TAG"
                        '''
                    }
                }
            }
        }
    }

    post {
        always {
            sh 'docker logout || true'
            deleteDir()
        }

    }
}
