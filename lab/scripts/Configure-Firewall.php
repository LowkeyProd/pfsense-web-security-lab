<?php
/* Apply only to the newly created WebSec pfSense guest, after installation. */
require_once('config.inc');
require_once('auth.inc');

foreach (['em0'=>'00:50:56:20:00:10','em1'=>'00:50:56:20:00:30','em2'=>'00:50:56:20:00:20'] as $interface=>$mac) {
    if (strpos(shell_exec('/sbin/ifconfig '.escapeshellarg($interface)), $mac) === false) {
        throw new RuntimeException('Wrong target VM/interface: '.$interface);
    }
}
$credentials=$credentials??json_decode(file_get_contents('/root/websec-credentials.json'),true,512,JSON_THROW_ON_ERROR);
$publicKey=$publicKey??trim(file_get_contents('/root/websec-admin.pub'));
if (strlen($credentials['admin_password']??'')<20 || !filter_var($credentials['client_ip']??'',FILTER_VALIDATE_IP)) {
    throw new RuntimeException('Invalid lab deployment profile');
}
if (!str_starts_with($publicKey,'ssh-ed25519 ')) { throw new RuntimeException('Unexpected lab public key'); }

config_set_path('system/hostname','fw-websec');
config_set_path('system/domain','lab.home.arpa');
config_set_path('system/timezone','Asia/Ho_Chi_Minh');
config_del_path('system/disableantilockout');
config_set_path('system/webgui/noantilockout',true);
config_set_path('system/ssh',['enable'=>'enabled','sshdkeyonly'=>'enabled','port'=>'22']);
config_set_path('system/webgui/protocol','https');
config_set_path('system/webgui/port','443');

$users=config_get_path('system/user',[]);
$adminFound=false;
foreach($users as &$user){
    if(($user['name']??'')==='admin'){
        $user['bcrypt-hash']=password_hash($credentials['admin_password'],PASSWORD_BCRYPT);
        $user['authorizedkeys']=base64_encode($publicKey."\n");
        $adminFound=true;
    }
}
unset($user);
if(!$adminFound){throw new RuntimeException('Default admin account was not found');}
config_set_path('system/user',$users);

$wan=config_get_path('interfaces/wan',[]);
$wan['if']='em0';$wan['enable']='';$wan['ipaddr']='dhcp';
unset($wan['blockpriv'],$wan['blockbogons'],$wan['ipaddrv6'],$wan['dhcp6-duid'],$wan['track6-interface'],$wan['track6-prefix-id']);
config_set_path('interfaces/wan',$wan);
config_set_path('interfaces/lan',['if'=>'em1','descr'=>'LAN','enable'=>'','ipaddr'=>'192.168.139.10','subnet'=>'24']);
config_set_path('interfaces/opt1',['if'=>'em2','descr'=>'DMZ','enable'=>'','ipaddr'=>'10.10.20.1','subnet'=>'24']);
config_set_path('dhcpd',[]);
config_set_path('dhcpdv6',[]);
config_set_path('unbound/enable',true);
// Filtering prevents access to the resolver from WAN. Keep automatic local ACLs.
config_set_path('unbound/active_interface','all');
config_set_path('unbound/outgoing_interface','all');

$aliases=[
 ['name'=>'LAB_ADMIN','type'=>'host','address'=>'192.168.139.1','descr'=>'Windows host management adapter'],
 ['name'=>'LAB_CLIENTS','type'=>'host','address'=>$credentials['client_ip'].' 192.168.190.1','descr'=>'Dedicated test client and Windows WAN-side adapter'],
 ['name'=>'WAF_HOST','type'=>'host','address'=>'10.10.20.10','descr'=>'Ubuntu WAF Docker host'],
 ['name'=>'INTERNAL_NETS','type'=>'network','address'=>'192.168.139.0/24 10.10.20.0/24 192.168.190.0/24','descr'=>'Lab internal and upstream private networks'],
 ['name'=>'PF_ADMIN_PORTS','type'=>'port','address'=>'22 443','descr'=>'SSH and HTTPS management'],
 ['name'=>'WEB_ADMIN_PORTS','type'=>'port','address'=>'22 8080 8443','descr'=>'Ubuntu SSH and WAF listeners'],
 ['name'=>'UPDATE_PORTS','type'=>'port','address'=>'80 443','descr'=>'Temporary package download ports']
];
config_set_path('aliases/alias',$aliases);

$tracker=1900000000;
$rules=[];
function lab_make_rule($type,$interface,$source,$destination,$port=null,$protocol=null,$description=''){
    global $tracker;
    $rule=['type'=>$type,'interface'=>$interface,'ipprotocol'=>'inet','source'=>$source,'destination'=>$destination,
           'descr'=>$description,'tracker'=>(string)++$tracker,'log'=>''];
    if($protocol!==null){$rule['protocol']=$protocol;}
    if($port!==null){$rule['destination']['port']=$port;}
    return $rule;
}
function lab_addr($value){return ['address'=>$value];}
function lab_network($value){return ['network'=>$value];}
function lab_any(){return ['any'=>''];}

$nat=[];
foreach([['80','8080'],['443','8443']] as [$outside,$inside]){
    $association='nat_websec_'.$outside;
    $nat[]=['interface'=>'wan','ipprotocol'=>'inet','protocol'=>'tcp','source'=>lab_addr('LAB_CLIENTS'),
            'destination'=>lab_network('wanip')+['port'=>$outside],'target'=>'10.10.20.10','local-port'=>$inside,
            'descr'=>'WAN_'.$outside.'_TO_WAF','associated-rule-id'=>$association];
    $pass=lab_make_rule('pass','wan',lab_addr('LAB_CLIENTS'),lab_addr('WAF_HOST'),$inside,'tcp','WAN_'.$outside.'_TO_WAF');
    $pass['associated-rule-id']=$association;
    $rules[]=$pass;
}
$rules[]=lab_make_rule('block','wan',lab_addr('LAB_CLIENTS'),lab_any(),null,null,'WAN_LAB_BLOCK_OTHER');
$rules[]=lab_make_rule('pass','lan',lab_addr('LAB_ADMIN'),lab_network('lanip'),'PF_ADMIN_PORTS','tcp','LAN_ADMIN_PFSENSE');
$rules[]=lab_make_rule('pass','lan',lab_network('lan'),lab_network('lanip'),'53','tcp/udp','LAN_DNS');
$rules[]=lab_make_rule('pass','lan',lab_addr('LAB_ADMIN'),lab_addr('WAF_HOST'),'WEB_ADMIN_PORTS','tcp','LAN_ADMIN_WEB');
$rules[]=lab_make_rule('block','lan',lab_network('lan'),lab_any(),null,null,'LAN_DEFAULT_BLOCK');
$rules[]=lab_make_rule('pass','opt1',lab_addr('WAF_HOST'),lab_network('opt1ip'),'53','tcp/udp','DMZ_DNS');
$rules[]=lab_make_rule('pass','opt1',lab_addr('WAF_HOST'),lab_network('opt1ip'),'123','udp','DMZ_NTP');
$rules[]=lab_make_rule('block','opt1',lab_network('opt1'),lab_addr('INTERNAL_NETS'),null,null,'DMZ_BLOCK_INTERNAL');
$updates=lab_make_rule('pass','opt1',lab_addr('WAF_HOST'),lab_any(),'UPDATE_PORTS','tcp','DMZ_TEMP_UPDATES');
$updates['disabled']='';
$rules[]=$updates;
$rules[]=lab_make_rule('block','opt1',lab_network('opt1'),lab_any(),null,null,'DMZ_DEFAULT_BLOCK');
config_set_path('filter/rule',$rules);
config_set_path('nat/rule',$nat);
config_set_path('nat/outbound/mode','automatic');

write_config('WebSec lab: WAN to WAF NAT, isolated DMZ, management rules, SSH key and admin password');
foreach($users as $user){if(($user['name']??'')==='admin'){local_user_set($user);}}
if(is_file('/conf/trigger_initial_wizard')){unlink('/conf/trigger_initial_wizard');}
if(is_file('/root/websec-credentials.json')){unlink('/root/websec-credentials.json');}
echo "Saved WebSec firewall configuration. Apply with /etc/rc.reload_all.\n";
echo "Rules: ".count($rules)."; NAT rules: ".count($nat)."; client: ".$credentials['client_ip']."\n";
