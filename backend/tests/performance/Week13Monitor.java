import javax.management.*;
import javax.management.openmbean.CompositeData;
import javax.management.remote.*;
import java.io.*;
import java.util.*;

/** Read-only localhost JMX collector for the disposable application. */
public class Week13Monitor {
    public static void main(String[] args) throws Exception {
        var url = new JMXServiceURL("service:jmx:rmi:///jndi/rmi://127.0.0.1:" + args[0] + "/jmxrmi");
        try (var connector = JMXConnectorFactory.connect(url);
             var out = new PrintWriter(new FileWriter(args[1]))) {
            var server = connector.getMBeanServerConnection();
            out.println("timestamp,heap_used_mb,heap_committed_mb,gc_count,gc_ms,java_threads,db_active,db_idle,db_pending,db_total");
            while (true) {
                var memory = (CompositeData) server.getAttribute(new ObjectName("java.lang:type=Memory"), "HeapMemoryUsage");
                long count = 0, ms = 0;
                for (var gc : server.queryNames(new ObjectName("java.lang:type=GarbageCollector,*"), null)) {
                    count += ((Number)server.getAttribute(gc,"CollectionCount")).longValue();
                    ms += ((Number)server.getAttribute(gc,"CollectionTime")).longValue();
                }
                int active=0,idle=0,pending=0,total=0;
                for(var pool:server.queryNames(new ObjectName("com.zaxxer.hikari:type=Pool (*)"),null)) {
                    active += ((Number)server.getAttribute(pool,"ActiveConnections")).intValue();
                    idle += ((Number)server.getAttribute(pool,"IdleConnections")).intValue();
                    pending += ((Number)server.getAttribute(pool,"ThreadsAwaitingConnection")).intValue();
                    total += ((Number)server.getAttribute(pool,"TotalConnections")).intValue();
                }
                out.printf(Locale.ROOT,"%d,%.3f,%.3f,%d,%d,%s,%d,%d,%d,%d%n",System.currentTimeMillis(),
                    ((Number)memory.get("used")).doubleValue()/1048576,
                    ((Number)memory.get("committed")).doubleValue()/1048576,count,ms,
                    server.getAttribute(new ObjectName("java.lang:type=Threading"),"ThreadCount"),active,idle,pending,total);
                out.flush();
                Thread.sleep(1000);
            }
        }
    }
}
