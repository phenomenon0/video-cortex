#version 300 es
// Beetle wing cases opening along a seam
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-animal-lib-09-beetle-wing-cases-opening-along-a-seam
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uOpen;
uniform float uTime;
out vec4 fragColor;
const float PI=3.14159265359, TAU=6.28318530718;
float sat(float x){return clamp(x,0.,1.);}
float sq(float x){return x*x;}
float gauss(float x){return exp(-x*x);}
mat2 spin(float a){float c=cos(a),s=sin(a);return mat2(c,s,-s,c);}
float rand(vec2 cell){
    uvec2 k=uvec2(ivec2(cell)); uint h=k.x*1597334677u+k.y*3812015801u+1136930381u;
    h=(h^(h>>16u))*2246822519u;return float(h^(h>>13u))/4294967295.;
}
float noise2(vec2 p){
    vec2 i=floor(p),f=fract(p); f=f*f*(3.-2.*f);
    return mix(mix(rand(i),rand(i+vec2(1,0)),f.x),mix(rand(i+vec2(0,1)),rand(i+1.),f.x),f.y);
}
float grain(vec2 p){return .52*noise2(p)+.30*noise2(3.7*p)+.18*noise2(12.6*p);}
vec2 screen(){return (2.*gl_FragCoord.xy-uResolution)/min(uResolution.y,.95*uResolution.x);}
float pixel(){return 2./min(uResolution.y,.95*uResolution.x);}
float capsule(vec3 p,vec3 a,vec3 b,float ra,float rb){vec3 d=b-a;float t=sat(dot(p-a,d)/dot(d,d));return length(p-a-t*d)-mix(ra,rb,t);}
float oval(vec3 p,vec3 r){return (length(p/r)-1.)*min(r.x,min(r.y,r.z));}
// Filmic fit by Krzysztof Narkowicz.
uniform int uLightMode;
uniform int uCamMode;
float g,h,phase;
mat2 yaw,lift,roll,fan;
const vec3 pivot=vec3(.206,.281,.412);
vec3 local(vec3 q){
    q-=pivot;
    q.xy=yaw*q.xy;q.xz=roll*q.xz;q.yz=lift*q.yz;
    return q+pivot;
}
float land(vec2 p){return -.041+.026*p.y-.035*sq(p.x-.24)+.017*sin(4.*p.y+2.*p.x);}
vec2 add(vec2 a,float d,float id){return d<a.x?vec2(d,id):a;}
vec2 scene(vec3 p){
    vec3 q=vec3(abs(p.x),p.yz);
    vec3 e=local(q)-vec3(0,-.163,.238);
    e.x*=1.-.135*e.y;
    vec3 r=vec3(.484,.709,.39);
    float shell=max(max(abs(oval(e,r)+.013)-.013,.006-e.x),max(e.y-.445+.8*max(0.,e.x-.264),-e.z+.006))-.004;
    vec2 a=vec2(shell,2.);
    a=add(a,capsule(local(q),pivot,vec3(.211,.263,.46),.025,.022),8.);
    vec3 b=q-vec3(0,-.15,.18);
    float abd=oval(b,vec3(.397,.625,.204));
    a=add(a,abd,1.);
    // Flight thorax and paired axillary joints
    a=add(a,oval(q-vec3(0,.195,.302),vec3(.306,.155,.148)),8.);
    a=add(a,capsule(q,vec3(.166,.216,.409),pivot,.031,.031),8.);
    if(q.y>.095||a.x>.15-q.y){
        vec3 t=q-vec3(0,.324,.272);
        t.x*=1.+.92*t.y;
        a=add(a,max(oval(t,vec3(.385,.276,.242)),.267-q.y)-.008,4.);
        a=add(a,oval(q-vec3(0,.583,.201),vec3(.222,.193,.153)),5.);
        a=add(a,oval(q-vec3(.17,.63,.238),vec3(.061,.078,.071)),6.);
    }
    if(q.y>.48||a.x>.665-q.y){
        vec3 u=vec3(.125,.708,.215);
        float m=.021*sin(phase*2.+2.*sign(p.x));
        vec3 v=u+vec3(.052,.094,.04),w=v+vec3(.126+m,.071-m,.013);
        a=add(a,capsule(q,u,v,.015,.01),7.);
        a=add(a,capsule(q,v,w,.009,.007),7.);
        a=add(a,capsule(q,w,w+vec3(.039,.014-m,.002),.013,.019),7.);
        a=add(a,capsule(q,vec3(.072,.738,.15),vec3(.12,.81,.109),.024,.01),7.);
    }
    float bound=max(q.x<.19?.19-q.x:0.,q.z-.26);
    if(bound<a.x){
        float side=sign(p.x);
        for(int i=0;i<3;i++){
            float j=float(i),f=1.-j;
            vec3 u=vec3(.21,.342-j*.262,.149);
            vec3 v=vec3(.414+.042*j,u.y+.124*f+.02*side,.17);
            vec3 w=vec3(.49+.049*j,v.y+.20*f-.067+.034*side,.0);
            w.z=land(vec2(side*w.x,w.y))+.05;
            vec3 t=w+vec3(.077,.056*f-.014,0);
            t.z=land(vec2(side*t.x,t.y))+.018;
            vec3 c=t+vec3(.039,.046*f,.0);
            c.z=land(vec2(side*c.x,c.y))+.002;
            float d=min(capsule(q,u,v,.053,.034),capsule(q,v,w,.023,.029));
            d=min(d,capsule(q,w,t,.018,.017));
            d=min(d,capsule(q,t,c,.013,.003));
            vec3 hook=c+vec3(-.003,.015*f+.008,.006);
            d=min(d,capsule(q,t,hook,.01,.003));
            d=min(d,capsule(q,mix(t,w,.37),t,.019,.015));
            a=add(a,d,7.);
        }
    }else a.x=min(a.x,bound);
    return a;
}
vec3 norm(vec3 p){
    const vec2 k=vec2(1,-1);
    return normalize(k.xyy*scene(p+k.xyy*.001).x+k.yyx*scene(p+k.yyx*.001).x+
        k.yxy*scene(p+k.yxy*.001).x+k.xxx*scene(p+k.xxx*.001).x);
}
float shadow(vec3 p,vec3 L){
    float t=.012,s=1.;
    for(int i=0;i<32;i++){
        float d=scene(p+t*L).x;
        s=min(s,mix(1.,sat(5.*d/t),1.-smoothstep(1.6,2.4,t)));
        t+=max(.009,d);
        if(s<.01||t>2.45)break;
    }
    return sat(s);
}
// Distance to the cell centre and to the interface between neighbouring areoles
vec2 cells(vec2 p){
    vec2 f=fract(p);float a=4.,b=4.;
    for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
        vec2 k=vec2(i,j),c=floor(p)+k;
        vec2 x=k+.08+.84*vec2(rand(c),rand(c+13.))-f;
        float d=dot(x,x);
        b=min(b,max(a,d));a=min(d,a);
    }
    return vec2(sqrt(a),sqrt(b)-sqrt(a));
}
vec3 leaf(vec2 p,vec3 L,float sh){
    vec2 q=spin(.58)*p;
    q.x+=.08*sin(q.y*2.)+.58;
    float y=q.y-.62*abs(q.x)-.14*sq(q.x);
    float ridge=abs(sin(y*6.+.7*sin(y*3.)+.3*q.x))*.16;
    vec2 st=vec2(q.x,y)+.022*vec2(noise2(q*9.),noise2(q*12.));
    float vein=gauss(q.x/.026)+.55*gauss(ridge/.011)*exp(-abs(q.x));
    vec2 a=cells(st*vec2(8,12));
    float b=cells(36.*st).y;
    float chlor=grain(st*4.)+.09*noise2(st*41.);
    vec3 c=mix(vec3(.006,.032,.018),vec3(.056,.159,.033),sat(chlor*1.27-.17));
    c*=.72+.35*a.x+.29*noise2(st*188.);
    c+=vec3(.072,.089,.023)*(vein+.32*gauss(a.y/.09)+.14*gauss(b/.11));
    float sun=.76+.34*sin(2.*p.x-3.*p.y)+.21*noise2(p*3.);
    float edge=q.x+.05*sin(q.y*3.)+.6;
    vec3 grove=mix(vec3(.005,.019,.012),vec3(.068,.137,.033),smoothstep(.17,.87,grain(p*1.5)));
    return mix(grove,c*(.21+1.05*sh)*sun,smoothstep(-.053,.053,edge));
}
vec3 shade(vec3 p,vec3 n,vec3 V,vec3 L,float id){
    float sh=shadow(p+n*.006,L);
    float ao=1.;
    for(int j=1;j<=3;j++){
        float t=.023*float(j*j);
        ao*=.65+.35*sat(scene(p+t*n).x/t);
    }
    vec3 c=vec3(.009,.007,.006);float polish=.65;
    vec2 uv=vec2(abs(p.x),p.y);
    if(id==2.){
        vec3 e=local(vec3(uv,p.z));
        uv=vec2(e.x-.54*e.z,e.y-.19*e.z)+sign(p.x)*3.;
        vec2 s=e.xy;
        float d=min(length((s-vec2(.24,.041))/vec2(.101,.107)),length((s-vec2(.216,-.496))/vec2(.098,.102)));
        d=min(d,min(length((s-vec2(.391,-.201))/vec2(.074,.101)),length((s-vec2(0,.2))/vec2(.082,.088))));
        d+=.095*(grain(52.*uv)-.5)+.06*sin(s.x*45.+s.y*36.);
        c=mix(vec3(.008,.004,.004),mix(vec3(.263,.003,.001),vec3(.81,.042,.004),grain(uv*6.)),smoothstep(.973,1.027,d));
        c*=.42+.58*smoothstep(.002,.016,e.x);
    }else if(id==1.){
        float segment=6.4*(p.y+.76+.178*sq(p.x/.4));
        float t=fract(segment+.14*sin(segment*1.1)+.024*grain(p.xy*28.));
        c=mix(vec3(.025,.01,.006),vec3(.074,.026,.009),smoothstep(.04,.85,t));
        c*=.4+.6*smoothstep(.0,.079,t);
        n.y+=.21*gauss((t-.86)/.089)-.24*gauss((t-.112)/.065);
        polish=.28;
    }else if(id==4.||id==5.){
        float d=id==4.?uv.x+.68*(uv.y-.47)-.189-.035*sin(26.*uv.y):
          .039-length((uv-vec2(.101,.699))*vec2(1.,1.41));
        c=mix(c,vec3(.61,.512,.313),smoothstep(-.005,.005,d+.011*(noise2(uv*91.)-.5)));
    }else if(id==7.){c=vec3(.019,.008,.004);polish=.39;}
    vec2 a=cells(uv*54.);
    float pit=gauss(a.x/.145)*smoothstep(.21,.71,noise2(uv*31.));
    n=normalize(n+vec3(noise2(uv*230.)-.5,noise2(uv*290.)-.5,0)*.049+vec3(.07,-.09,.022)*pit);
    c*=1.-.35*pit;
    vec3 R=reflect(-V,n);
    float f=.043+.65*pow(max(0.,1.-dot(n,V)),5.);
    float key=max(0.,dot(n,L));
    vec3 env=vec3(.23,.32,.43)*smoothstep(.06,.56,R.z)+vec3(.13,.22,.041)*sat(-R.z);
    vec3 H=normalize(L+V);
    env+=vec3(1,.91,.77)*sh*(3.*pow(sat(dot(H,n)),42.)+23.*pow(sat(dot(H,n)),395.));
    env+=vec3(.65,.83,1.)*3.*pow(sat(dot(R,normalize(vec3(.87,.22,.38)))),37.);
    // Broken canopy reflected in the waxy cuticle
    vec2 sky=spin(.39)*R.xy;
    float gap=gauss((sky.y+.31)/.091)*gauss((sky.x+.28)/.52);
    env+=vec3(.73,.87,1.)*(gap*5.7+.5*smoothstep(.41,.65,grain(sky*5.)))*smoothstep(.0,.4,R.z);
    return ao*(c*(.17+.14*n.z+1.33*key*sh)+polish*f*env);
}
float line(vec2 p,vec2 a,vec2 b){vec2 d=b-a;return length(p-a-d*sat(dot(p-a,d)/dot(d,d)));}
vec3 wing(vec3 C,vec3 O,vec3 V,float farT){
    float side=sign((O-1.55*V).x);
    V.x*=side;O.x*=side;
    // Basal panel keeps its length. The distal fan projects past its fold
    // only during deployment; residual corrugation flattens at full span.
    float len=.59+.69*h;
    float bend=h*(1.-h);
    float k=(O.z-.42)/V.z;
    vec2 s;
    for(int i=0;i<5;i++){
        s=fan*((O-k*V).xy-vec2(.159,.214));
        float t=-s.y/len;
        k=(O.z-.42+.047*t*t-.103*t*h-.014*sin(s.x*27.+4.*t)*t
            -bend*.63*smoothstep(.43,.96,t))/V.z;
    }
    float t=-s.y/len;
    float span=.077+.135*h;
    float u=-s.y/1.28;
    float width=span*sqrt(max(0.,1.-sq(2.*t-1.)))*(.62+.63*t);
    // A broader anal lobe and a shallow notch at the folding joint.
    float x=s.x+.027*t+h*.036*sin(t*4.);
    if(x<0.)width*=1.+h*(.13*gauss((t-.33)/.14)-.14*gauss((t-.58)/.062));
    if(k>=farT||t<=0.||t>=1.||abs(x)>width)return C;
    vec2 q=vec2(u,x/span*.2);
    q.y+=.009*sin(u*17.+q.y*21.)+.003*sin(u*51.+q.y*16.);
    vec2 fork=vec2(.492,.123),joint=vec2(.612,-.021);
    float d=min(line(q,vec2(0),fork),line(q,fork,vec2(.961,.112)));
    d=min(d,line(q,vec2(.028,0),vec2(.52,-.208)));
    d=min(d,line(q,vec2(.24,.05),joint));
    d=min(d,line(q,joint,vec2(.782,-.216)));
    d=min(d,line(q,joint,fork));
    d=min(d,line(q,joint,vec2(1.,.02)));
    float minor=min(line(q,vec2(.318,-.127),vec2(.704,-.14)),line(q,vec2(.318,-.127),joint));
    minor=min(minor,line(q,vec2(.38,.028),vec2(.31,-.136)));
    minor=min(minor,line(q,vec2(.742,.0),vec2(.83,.114)));
    float v=max(gauss(min(d,width-abs(x))/(.0057-.003*u)),.66*gauss(minor/.0024));
    float fold=q.x-.59+.41*q.y;
    float crease=gauss(fold/.011)+.55*gauss((q.x-.64-.7*q.y)/.023);
    float ribs=.5+.5*cos(119.*q.y+9.*u+7.*grain(q*6.));
    vec3 film=vec3(.198,.161,.102)+.12*crease+.027*ribs
        +.033*cos(vec3(1,2,4)+s.x*23.+t*7.+grain(q*7.)*5.);
    film+=vec3(.17,.167,.13)*gauss((d-.007)/.004);
    film*=.73+.31*grain(q*161.)+.17*h;
    return mix(mix(C*vec3(.96,.9,.79),film,.21+.11*ribs+.28*crease),vec3(.039,.017,.005),.85*v);
}
vec3 render(vec2 uv){
    vec3 V=normalize(vec3(.18,.29,1));
    vec3 X=normalize(cross(vec3(0,1,0),V)),Y=cross(V,X);
    uv=spin(.35)*uv;
    vec3 O=V*1.68+vec3(0,-.102,.27)+(X*uv.x+Y*uv.y)*(uCamMode==1?.488:1.18);
    vec3 L=normalize(uLightMode==2?vec3(-1,.1,.23):uLightMode==3?vec3(.4,1,.37):vec3(-.63,.46,.91));
    float ground=O.z/V.z;
    for(int i=0;i<4;i++)ground=(O.z-land((O-ground*V).xy))/V.z;
    float t=.06;
    vec2 a;
    for(int i=0;i<186;i++){
        a=scene(O-t*V);
        if(a.x<.00057||t>ground)break;
        t+=.83*a.x;
    }
    vec3 c;
    if(t>=ground||a.x>.00058){
        t=ground;
        vec3 p=O-t*V;
        c=leaf(p.xy,L,shadow(p,L))*(.8+.2*L.z);
    }else{
        vec3 p=O-t*V;c=shade(p,norm(p),V,L,a.y);
    }
    return wing(c,O,V,t);
}
void main(){
    phase=TAU*fract(uTime/3.);
    float a=.5-.5*cos(phase);
    g=sat(smoothstep(.024,.79,a)+.43*uOpen);
    h=smoothstep(.47,.95,a)*smoothstep(.62,.96,g);
    yaw=spin(-1.03*g);lift=spin(.40*g);roll=spin(.26*g);fan=spin(-.33*h);
    vec2 uv=screen(),j=pixel()*vec2(.23,.17);
    vec3 c=.5*(render(uv-j)+render(uv+j));
    c*=1.19-.19*dot(uv,uv);
    c=clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.);
    c=pow(c,vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1);
}
