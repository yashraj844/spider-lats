pipeline {
    agent any

    stages {
        stage('Hello') {
            steps {
                sh 'echo "Jenkins pulled Beacon successfully!"'
                sh 'git log -1 --oneline'
            }
        }
    }
}
