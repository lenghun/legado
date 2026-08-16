$env:JAVA_HOME='E:\soft\DevEco Studio\jbr'
$env:DEVECO_SDK_HOME='E:\soft\DevEco Studio\sdk'
$env:PATH='E:\soft\DevEco Studio\jbr\bin;' + $env:PATH
& 'E:\soft\DevEco Studio\tools\hvigor\bin\hvigorw.bat' --mode module -p module=entry@default -p product=default assembleHap --no-daemon
