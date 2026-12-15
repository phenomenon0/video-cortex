#version 300 es
// Filmic curve by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-mechanical-lib-09-telescoping-tube-with-collar
// Telescoping tube with collar | knurled locking sleeve
// WebGL2: fullscreen triangle; set uResolution to the framebuffer dimensions.
precision highp float;
precision highp int;
uniform int uCamMode, uLightMode;
uniform float uOpen; // 0 = sectioned exhibit, 1 = intact assembly
uniform vec2 uResolution;
uniform float uTime;
float retraction;
out vec4 fragColor;
const float PI=3.14159265, TAU=6.28318531;
const float STEEL=1., BRASS=2., OXIDE=3., ALLOY=4., RUBBER=5., ENAMEL=6., GROUND=7., POLISHED=8.;
float pixel;
mat2 turn(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float azimuth(vec2 p){return atan(p.y,p.x+1.e-8);}
float squared(float v){return v*v;}
float box2(vec2 p,vec2 b){vec2 v=abs(p)-b;return length(max(v,0.))+min(max(v.x,v.y),0.);}
vec2 unite(vec2 a,vec2 b){return a.x<b.x?a:b;}
vec2 foldSector(vec2 p,float count){
    float a=mod(azimuth(p)+PI/count,TAU/count)-PI/count;
    return length(p)*vec2(cos(a),sin(a));
}
const float ROLL=0.725;
const vec3 CAMERA=vec3(1.88,-3.02,1.91),TARGET=vec3(-.15,0,.455);
const vec3 BOUNDS_MIN=vec3(-2.24,-.64,0.),BOUNDS_MAX=vec3(2.22,.64,1.25);
const vec2 FRAME=vec2(4.35,2.87);
const vec3 FLOOR_TINT=vec3(.158,.152,.168);
float tube(float r,float x,float a,float b,float outer,float inner,float bevel){
    vec2 q=vec2(r-(inner+outer)*.5,x-(a+b)*.5);
    return box2(q,vec2(.5*(outer-inner),.5*(b-a))-bevel)-bevel;
}
vec3 lamp;
vec2 scene(vec3 p){
    p.z-=.56;
    float r=length(p.yz),x=p.x;
    // Two equal-radius bearing lands on the bench. Rear bumper seats on the barrel.
    float body=tube(r,x,-2.13,-.244,.442,.319,.01);
    // Matched helical flanks with runout at both ends of the reduced spigot.
    float thread=0.;
    if(x>-.39 && x<-.244){
        float f=abs(fract(x/.034-azimuth(p.yz)/TAU)-.5);
        thread=.011*clamp((f-.055)/.39,0.,1.)*
               clamp(min(x+.39,-.244-x)/.019,0.,1.);
    }
    body=max(body,min(x+.456,r-.412+thread));
    body=max(body,.009-length(vec2(x+1.796,r-.442)));
    body=max(body,.006-length(vec2(x+1.763,r-.442)));
    vec2 part=vec2(body,OXIDE);
    float boot=tube(r,x,-2.17,-1.902,.56,.442,.028);
    boot=max(boot,.014-length(vec2(x+2.04,r-.559)));
    part=unite(part,vec2(boot,RUBBER));
    part=unite(part,vec2(tube(r,x,-1.902,-1.852,.469,.442,.006),BRASS));
    part=unite(part,vec2(tube(r,x,-.456,-.402,.472,.412,.007),ALLOY));
    part=unite(part,vec2(tube(r,x,-.974,-.786,.319,.295,.004),RUBBER));
    part=unite(part,vec2(tube(r,x,-.99,1.273,.295,.227,.006),STEEL));
    part=unite(part,vec2(tube(r,x+retraction,.78,2.14,.21,.158,.008),ALLOY));
    part=unite(part,vec2(tube(r,x,.796,.911,.227,.21,.004),RUBBER));
    float cap=tube(r,x,1.184,1.371,.338,.21,.011);
    cap=max(cap,min(1.273-x,.295-r));
    cap=max(cap,.009-length(vec2(x-1.242,r-.337)));
    part=unite(part,vec2(cap,OXIDE));
    part=unite(part,vec2(tube(r,x,1.371,1.395,.301,.21,.005),BRASS));
    if(max(abs(x)-.401,r-.56)>part.x)return part;
    // Common conical seating surface, followed by a captured wiper.
    float seat=.412-.048*clamp((x+.116)/.316,0.,1.);
    float collet=tube(r,x,-.244,.238,seat,.295,.006);
    vec2 slot=foldSector(turn(-.16)*p.yz,6.);
    collet=max(collet,.014-length(vec2(slot.y,min(x+.141,0.))));
    part=unite(part,vec2(collet,BRASS));
    part=unite(part,vec2(tube(r,x,.238,.351,.364,.295,.009),RUBBER));
    float a=azimuth(p.yz);
    float tooth=min(abs(fract(9.6*x+6.36619772*a+.5)-.5),
                    abs(fract(9.6*x-6.36619772*a+.5)-.5));
    float band=smoothstep(-.326,-.304,x)*(1.-smoothstep(.19,.212,x));
    float outer=.56-.022*band*(1.-smoothstep(.01,.405,tooth))
                 -.114*clamp((x-.244)/.102,0.,1.);
    outer-=.009*(1.-smoothstep(.002,.012,abs(x+.34)));
    outer-=.008*(1.-smoothstep(.002,.012,abs(x-.222)));
    float nut=tube(r,x,-.39,.346,outer,seat-thread,.009);
    float cut=min(-p.y-.067,p.z-.055)-clamp(uOpen,0.,1.)*.6;
    float edge=max(nut,cut);
    edge=max(edge,(nut+cut+.005)*.7071);
    return unite(part,vec2(edge,cut>nut-.004?POLISHED:OXIDE));
}
float noiseCell(vec2 uv){
    uvec2 q=uvec2(ivec2(floor(uv)));
    uint h=q.x*1597334677u+q.y*3812015801u;
    h=(h^(h>>16))*2246822519u;
    return float(h^(h>>13))*(1./4294967296.);
}
float grain2(vec2 p){
    vec2 f=fract(p); f=f*f*(3.-2.*f);
    return mix(mix(noiseCell(p),noiseCell(p+vec2(1,0)),f.x),
               mix(noiseCell(p+vec2(0,1)),noiseCell(p+1.),f.x),f.y)-.5;
}
// The studio is evaluated in reflection space. Large rectangular cards give
// polished curved surfaces continuous bands and distinguish adjacent facets.
float card(vec3 r,vec3 direction,vec2 halfSize,float blur){
    vec3 w=normalize(direction),u=normalize(cross(vec3(0,0,1),w)),v=cross(w,u);
    float forward=dot(r,w);
    vec2 q=vec2(dot(r,u),dot(r,v))/max(forward,.01);
    return (1.-smoothstep(-blur,blur,box2(q,halfSize)))*smoothstep(.05,.25,forward);
}
vec3 studio(vec3 r,float rough){
    float b=.025+rough*rough*1.64;
    vec3 c=mix(vec3(.031,.039,.056),vec3(.21,.25,.32),smoothstep(.05,.93,r.z));
    float front=uLightMode==3?.14:1.;
    c+=front*vec3(3.8,3.44,2.98)*card(r,lamp,vec2(1.36,.163),b);
    c+=vec3(.86,1.17,1.59)*card(r,vec3(-.48,.9,.35),vec2(1.42,.107),b);
    c+=front*vec3(1.54,1.69,1.91)*card(r,vec3(-.62,-1.,-.19),vec2(1.34,.044),b);
    c+=vec3(1.7,1.46,1.18)*card(r,vec3(.54,.78,-.34),vec2(.28,.83),b);
    c+=vec3(.61,.78,1.)*card(r,vec3(.63,.51,.64),vec2(.46,.08),b);
    c+=vec3(.47,.59,.72)*card(r,vec3(-.54,-.61,-.8),vec2(1.21,.17),b);
    return c;
}
vec3 normalAt(vec3 p){
    const vec2 e=vec2(.0011,0.);
    return normalize(vec3(scene(p+e.xyy).x-scene(p-e.xyy).x,
        scene(p+e.yxy).x-scene(p-e.yxy).x,scene(p+e.yyx).x-scene(p-e.yyx).x));
}
float visibility(vec3 p){
    vec3 light=lamp;
    float shadow=1.,t=.024;
    for(int j=0;j<38;j++){
        float d=scene(p+t*light).x;
        shadow=min(shadow,2.55*d/t);
        if(d<.0008 || t>4.)break;
        t+=clamp(d,.012,.32);
    }
    return clamp(shadow,0.,1.);
}
vec3 nearbyReflection(vec3 p,vec3 ray,vec3 environment){
    float t=.015;
    for(int k=0;k<32;k++){
        vec3 q=p+ray*t;
        vec2 h=scene(q);
        if(h.x<.0013){
            vec3 n=normalAt(q);
            vec3 albedo=vec3(.50,.57,.64);
            if(h.y==BRASS || h.y==GROUND)albedo=vec3(.68,.35,.11);
            if(h.y==OXIDE || h.y==RUBBER)albedo=vec3(.079,.097,.105);
            if(h.y==ENAMEL)albedo=vec3(.046,.15,.14);
            float key=max(dot(n,lamp),0.);
            vec3 bounce=albedo*(.16+.35*key+.45*studio(reflect(ray,n),.38));
            return mix(environment,bounce,.78*(1.-smoothstep(.35,1.35,t)));
        }
        t+=max(.004,h.x*.87);
        if(t>1.35)break;
    }
    return environment;
}
vec3 exposure(vec3 c){
    return pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
}
vec3 render(vec2 samplePos){
    vec3 eye=normalize(CAMERA),right=normalize(cross(vec3(0,0,1),eye));
    vec3 up=cross(eye,right);
    vec2 uv=turn(-ROLL)*(samplePos-uResolution*.5)*pixel;
    vec3 origin=(uCamMode==1?vec3(.028,0,.56):TARGET)+eye*6.5+right*uv.x+up*uv.y;
    vec3 ray=-eye;
    float floorT=-origin.z/ray.z;
    // Slab intersection bounds both the primary march and the empty background.
    vec3 slab=(BOUNDS_MIN-origin)/ray,b=(BOUNDS_MAX-origin)/ray;
    vec3 enter=min(slab,b),leave=max(slab,b);
    float t=max(0.,max(enter.x,max(enter.y,enter.z)));
    float stop=min(floorT,min(leave.x,min(leave.y,leave.z)));
    vec2 hit=vec2(1.,0.);
    for(int k=0;k<200;k++){
        if(t>stop)break;
        hit=scene(origin+ray*t);
        if(hit.x<.00032)break;
        t+=hit.x*(abs(origin.x+ray.x*t)<.61?.49:.88);
    }
    bool object=t<=stop && hit.x<.00032;
    vec3 p=origin+ray*(object?t:floorT);
    vec3 n=object?normalAt(p):vec3(0,0,1);
    float shadow=visibility(p+n*.004);
    float ao=1.;
    for(int j=1;j<=3;j++){
        float s=.055*float(j*j);
        ao-=max(0.,s-scene(p+n*s).x)/s*(.22/float(j));
    }
    ao=clamp(ao,.32,1.);
    float key=max(0.,dot(n,lamp));
    if(!object){
        vec2 pool=p.xy+vec2(1.65,.55);
        float glow=.27+.76*exp(-.118*dot(pool,pool));
        float surface=1.+.18*grain2(p.xy*5.)+.15*grain2(p.xy*40.)+.19*grain2(p.xy*196.);
        float contact=exp(-3.*abs(p.y)-5.*max(abs(p.x+.82)-1.24,0.));
        return exposure(vec3(.056,.068,.092)*surface*glow*(.26+.74*shadow)*ao*(1.-.72*contact));
    }
    float x=p.x,r=length(p.yz-vec2(0,.56));
    float a=azimuth(p.yz-vec2(0,.56));
    float m=hit.y;
    // Keep the brushing in the sliding tube's own coordinates.
    if(m==ALLOY && r<.216)x+=retraction;
    vec2 uvMetal=vec2(x,a*r);
    vec3 tint=vec3(.58,.64,.69);
    float rough=.205;
    if(m==BRASS){ tint=vec3(.92,.415,.086);rough=.22; }
    if(m==OXIDE){ tint=vec3(.073,.139,.199);rough=.293; }
    if(m==RUBBER){ tint=vec3(.019,.022,.028);rough=.54; }
    if(m==ALLOY){ tint=vec3(.68,.71,.76);rough=.158; }
    if(m==POLISHED){ tint=vec3(.51,.56,.62);rough=.34; }
    float face=smoothstep(.65,.98,abs(n.x));
    float feed=mix(x,r,face);
    float turnMark=grain2(vec2(feed*184.,a*1.8))+.48*grain2(vec2(feed*427.,a*3.));
    float drag=grain2(vec2(x*4.,a*96.))+.55*grain2(vec2(x*16.,a*179.));
    float lay=m==STEEL||m==ALLOY?mix(drag,turnMark,face):turnMark;
    float bead=grain2(uvMetal*310.);
    float haze=grain2(uvMetal*9.)+.48*grain2(uvMetal*34.);
    if(m==POLISHED)lay=grain2(vec2((x+.25*r)*224.,r*8.));
    if(m==RUBBER)lay=bead;
    // Laser-darkened scale with half divisions and a common datum.
    if(m==STEEL && x>.36 && x<1.163){
        float k=(x-.402)/.045;
        float i=floor(k+.5);
        float span=mod(i,8.)==0.?.83:(mod(i,2.)==0.?.48:.275);
        float d=box2(vec2((k-i)*.045,(a-2.68+span*.5)*r),vec2(.0038,span*.5*r));
        float ink=1.-smoothstep(-pixel*.48,pixel*.48,d);
        tint=mix(tint,vec3(.009,.012,.015),ink);
        rough+=.22*ink;
    }
    float crest=m==OXIDE && abs(x+.057)<.25?smoothstep(.554,.56,r):0.;
    tint+=crest*vec3(.058,.056,.043);
    rough=clamp(rough+.055*haze+.061*lay+.03*bead-.09*crest,.095,.6);
    vec3 radial=vec3(0.,p.y,p.z-.56)/r;
    vec3 tangent=vec3(0.,-radial.z,radial.y);
    vec3 across=m==STEEL||m==ALLOY?tangent:vec3(1,0,0);
    vec3 slope=mix(across,radial,face)*(.039*lay)+bead*.021*tangent;
    vec3 ns=normalize(n+slope);
    vec3 ref=reflect(ray,ns);
    vec3 env=studio(normalize(ref+.226*vec3(p.xy,p.z-.56)),rough);
    float bore=smoothstep(.1,.8,-dot(n,radial));
    if(bore>.1 || abs(x)<.67 || face>.1 || abs(x-1.29)<.36)
        env=nearbyReflection(p+n*.004,ref,env);
    float fres=pow(1.-clamp(dot(ns,eye),0.,1.),5.);
    vec3 spec=env*mix(tint,vec3(.89),fres);
    vec3 col=spec*(.41+.59*shadow)+tint*(.049+.115*key*shadow);
    if(m==RUBBER)col=tint*(.46+key*shadow)+.027*env;
    col*=ao*ao*(1.+.24*lay+.12*bead+.095*haze)*(1.-.79*bore);
    return exposure(col);
}
void main(){
    // The main collet stays locked. Only the inner extension passes through the guide.
    float drive=.5-.5*cos(TAU*(fract(uTime/3.)-.4));
    retraction=.60*drive;
    vec2 resolution=max(uResolution,vec2(1.));
    pixel=max(FRAME.x/resolution.x,FRAME.y/resolution.y);
    lamp=normalize(uLightMode==2?vec3(-1.,-.36,.28):uLightMode==3?vec3(-.43,1.,.61):vec3(-.64,-.51,1.2));
    if(uCamMode==1)pixel*=.414;
    vec3 a=render(gl_FragCoord.xy+vec2(-.24,.19));
    vec3 b=render(gl_FragCoord.xy+vec2(.24,-.19));
    a=.5*(a+render(gl_FragCoord.xy+vec2(.14,.39)));
    b=.5*(b+render(gl_FragCoord.xy+vec2(-.14,-.39)));
    vec3 c=(a+b)*.5;
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
