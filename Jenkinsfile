pipeline {
    agent any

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
    }
}
