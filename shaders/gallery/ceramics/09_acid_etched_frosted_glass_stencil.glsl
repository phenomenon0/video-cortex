#version 300 es
// Acid-etched frosted glass stencil | optical transfer study
// Hash without sine: David Hoskins. Box distance: Inigo Quilez.
// ACES fit: Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md and credit.md.
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime, uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;

float pixel,gap;
float sq(float a){return a*a;}
float cover(float d,float w){return 1.-smoothstep(-w,w,d);}
float box(vec2 p,vec2 b){
    vec2 v=abs(p)-b;
    return length(max(v,0.))+min(max(v.x,v.y),0.);
}
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}
float vnoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}
// Clear resist surrounds all six separate etched elements.
float stencil(vec2 p){
    float r=length(p-vec2(-.34,.04));
    float field=max(dot(p,vec2(.8,.6))-.015,.215-r);
    float d=min(field,abs(r-.127)-.019);
    for(int i=0;i<3;i++){
        float k=float(i);
        d=min(d,box(p-vec2(.347+.05*k,.298-.164*k),vec2(.28-.05*k,.048)));
    }
    d=min(d,abs(box(p-vec2(.512,-.278),vec2(.093)))-.023);
    return max(d,box(p,vec2(.71,.51)));
}
// Clip against opposing pairs of planes. Return both surface normals so
// rays inside the polished mitres can continue through multiple reflections.
void slab(vec3 o,vec3 d,vec3 a,float h,inout vec2 t,inout vec3 front,inout vec3 back){
    float v=dot(a,d),s=v<0.?-1.:1.;
    float b=-dot(a,o)*s;
    vec2 ab=(b+vec2(-h,h))/max(abs(v),1.e-8);
    if(ab.x>t.x){t.x=ab.x;front=-s*a;}
    if(ab.y<t.y){t.y=ab.y;back=s*a;}
}
vec2 glass(vec3 o,vec3 d,out vec3 n,out vec3 m){
    vec2 t=vec2(-100.,100.);
    n=m=vec3(0.);
    slab(o,d,vec3(1,0,0),.8,t,n,m);
    slab(o,d,vec3(0,1,0),.6,t,n,m);
    slab(o,d,vec3(0,0,1),.068,t,n,m);
    for(int i=-1;i<=1;i+=2){
        float s=float(i);
        slab(o,d,vec3(s,0,1),.84,t,n,m);
        slab(o,d,vec3(0,s,1),.64,t,n,m);
        slab(o,d,vec3(s,1,0),1.382,t,n,m);
    }
    if(t.x>=t.y)return t;
    n=normalize(n);m=normalize(m);
    return t;
}
// Printed test target. Difference of two softened edges conserves line
// coverage when the scattered footprint grows wider than a line.
float stroke(float x,float h,float w){return cover(x-h,w)-cover(x+h,w);}
vec3 chart(vec2 p,float w){
    vec3 ink=vec3(.012,.028,.047),paper=vec3(.87,.79,.60);
    vec2 q=p-vec2(-.594,-.038);
    float r=length(q);
    vec3 c=mix(ink,vec3(.93,.088,.025),cover(r-.201,w));
    c=mix(c,paper,stroke(r-.302,.006,w));
    c=mix(c,ink,cover(r-.061,w));
    c=mix(c,paper,cover(r-.027,w));
    vec2 a=p-vec2(.204,.101);
    float bars=0.;
    for(int i=0;i<8;i++){
        float k=float(i);
        bars+=stroke(a.x+.265-.076*k,.008+.0028*k,w);
    }
    c=mix(c,paper,clamp(bars,0.,1.)*stroke(a.y,.327,w));
    c=mix(c,vec3(.94,.406,.046),stroke(p.y+.256,.014,w)*stroke(p.x-.11,.397,w));
    for(int i=0;i<3;i++)
        c=mix(c,paper,stroke(p.y+.358+.05*float(i),.006,w)*stroke(p.x-.11,.397,w));
    float grain=(vnoise(p*540.)-.5)*.075*exp(-w*130.);
    float diffuse=.31+.65*exp(-sq((p.x+.48)*.88)-sq((p.y-.48)*1.2));
    if(uLightMode==2)diffuse*=.57;
    if(uLightMode==3)diffuse*=1.75;
    // Broad source projected through the sample onto the matte card.
    vec2 hit=p+gap*vec2(-.52,.62);
    float pen=.05+.24*gap;
    float shadow=cover(box(hit,vec2(.8,.6)),pen);
    diffuse*=1.-shadow*(.095+.22*cover(stencil(hit),pen));
    return c*diffuse*(1.+grain)*(.43+.57*smoothstep(-.6,-.43,p.y));
}
vec3 bench(vec3 p){
    float b=box(p.xz,vec2(.782,.04));
    float ao=(1.-.89*exp(-max(0.,b)*34.))*(.48+.52*smoothstep(0.,.13,p.z+gap));
    float pool=exp(-sq(p.x+.8)-sq(p.z-.23));
    float tooth=.18*(vnoise(p.xz*207.)-.5)+.1*(vnoise(p.xz*29.)-.5);
    vec3 c=vec3(.046,.064,.078)*(.45+pool+tooth);
    c+=vec3(.023,.104,.078)*exp(-sq((p.z-.086)/.024))*cover(abs(p.x)-.76,.09);
    return c*ao;
}
vec3 studio(vec3 p,vec3 d,float rough){
    vec3 a=normalize(d+.44*p);
    float u=a.x-.31*a.y;
    float w=.014+rough;
    float strip=stroke(u+.721,.048,w)*smoothstep(-.48,.4,a.y);
    float top=stroke(a.y-.86,.12,w);
    float side=stroke(a.x-.94,.037,w);
    float key=stroke(u+.47,.06,.048+rough)*smoothstep(-.26,.6,a.y)*smoothstep(.1,.6,a.z);
    vec3 c=vec3(.032,.05,.073)*(.85+.55*a.y);
    c+=vec3(.77,.92,1.)*(strip*6.+side*3.+top*2.);
    c+=vec3(1.,.91,.75)*key*(uLightMode==2?10.:4.);
    return c;
}
vec3 background(vec3 o,vec3 d,float cone){
    float t=d.z<-.001?(-gap-o.z)/d.z:100.;
    float f=d.y<-.001?(-.6-o.y)/d.y:100.;
    if(t<30. && t>=0.){
        vec2 p=o.xy+d.xy*t;
        float w=pixel*(1.+t*.32)+cone*(.09+t);
        float card=cover(box(p-vec2(0,1.05),vec2(3.6,1.65)),w);
        if(card>.0){
            vec3 other=f<30.?bench(o+f*d):studio(o,d,cone);
            return mix(other,chart(p,w),card);
        }
    }
    if(f<30.)return bench(o+f*d);
    return studio(o,d,cone);
}
float fresnel(float c){return .0426+.9574*pow(clamp(1.-c,0.,1.),5.);}
vec3 plate(vec3 p,vec3 d,vec3 n){
    vec3 ray=refract(d,n,1./1.52),o=p;
    vec3 tint=vec3(1.),outDir=ray;
    float weight=1.;
    for(int i=0;i<7;i++){
        vec3 a,b;
        float h=glass(o,ray,a,b).y;
        o+=ray*h;
        tint*=exp(-vec3(1.87,.31,.70)*max(0.,h));
        outDir=refract(ray,-b,1.52);
        if(dot(outDir,outDir)>.01){
            weight=1.-fresnel(dot(outDir,b));
            break;
        }
        ray=reflect(ray,b);
        outDir=ray;
        weight=0.;
    }
    vec3 r=reflect(d,n);
    vec3 spec=studio(p,r,0.);
    // Narrow eased transitions along the ground edges. The polish catches
    // the long studio strip as the surface turns from face to mitre.
    vec3 q=abs(p);
    float edge=min(.8-q.x,.6-q.y);
    float seam=min(abs(edge-.028),abs(q.z-.04));
    if(n.z>.99)seam=abs(edge-.028);
    if(abs(n.z)<.01)seam=abs(q.z-.04);
    float glint=exp(-sq(seam/max(.00132,pixel*.56)));
    float light=.19+.81*sq(sin(6.*p.x+3.*p.y+7.*d.x));
    vec3 polish=vec3(.66,.96,1.)*glint*(.08+light*.83);
    if(n.z<.99){
        spec+=vec3(.08,.36,.27)*(.16+light);
        spec+=vec3(1.5,1.9,1.9)*exp(-sq((p.x+.45*p.y+d.x*1.6)/.17));
    }
    vec3 trans=background(o,outDir,0.)*weight*tint;
    vec3 clear=polish+mix(trans,spec,fresnel(-dot(n,d)));
    if(n.z<.99)return clear;
    float s=stencil(p.xy);
    if(s>pixel*2.)return clear;
    float grain=vnoise(p.xy*486.)-.5;
    float pits=vnoise(p.xy*1103.+5.)-.5;
    float relief=(grain*.21+pits*.31)*(1.-smoothstep(.002,.007,pixel));
    s+=grain*.00064;
    float frost=cover(s,pixel*.79);
    vec3 scatter=background(o,outDir,.245*(1.+relief))*tint*weight;
    vec3 satin=studio(p,r,.35)*.073+vec3(.133,.16,.175)*(1.+.57*p.y-.49*p.x);
    if(uLightMode==2)satin*=vec3(1.3,1.04,.82);
    if(uLightMode==3)satin*=1.65;
    vec3 etched=scatter*.83+satin*(1.+relief);
    vec2 grad=vec2(stencil(p.xy+vec2(.0005,0))-stencil(p.xy-vec2(.0005,0)),
                   stencil(p.xy+vec2(0,.0005))-stencil(p.xy-vec2(0,.0005)))*1000.;
    float rake=dot(grad,vec2(-.8,.6));
    float rim=exp(-sq(s/max(.00063,pixel*.61)));
    float slope=rim*min(1.,.001/pixel);
    return mix(clear,etched,frost)*(1.+.26*min(0.,rake)*slope)+vec3(.19,.24,.23)*max(0.,.36+.78*rake)*slope;
}
vec3 sampleScene(vec2 xy){
    float phase=6.2831853*fract(uTime/3.);
    float az=.36+.15*cos(phase+2.45);
    float el=.204+.042*sin(phase+2.45);
    vec3 at=vec3(.028,-.02,0.);

    if(uCamMode==1){at=vec3(-.231,.057,.068);}
    vec3 toward=vec3(sin(az)*cos(el),sin(el),cos(az)*cos(el));
    vec3 eye=at+3.7*toward;
    vec3 right=vec3(cos(az),0,-sin(az));
    vec2 q=(xy-.5*uResolution)*pixel;
    vec3 d=normalize(-3.7*toward+right*q.x+cross(toward,right)*q.y);
    vec3 n,m;
    vec2 t=glass(eye,d,n,m);
    if(t.x<t.y)return plate(eye+t.x*d,d,n);
    vec3 c=background(eye,d,0.);
    if(d.y<-.001){
        vec3 p=eye-d*((eye.y+.6)/d.y);
        if(p.z>-gap){
            d.y=-d.y;
            t=glass(p,d,n,m);
            if(t.x<t.y && t.x>0.){
                float gloss=.18*exp(-t.x*4.6);
                c=mix(c,plate(p+t.x*d,d,n),gloss);
            }
        }
    }
    return c;
}
void main(){
    gap=.49+1.22*clamp(uOpen,0.,1.);
    pixel=(uCamMode==1?.63:1.64)/max(1.,min(uResolution.y,.75*uResolution.x));
    vec3 c=vec3(0.);
    for(int i=0;i<4;i++){
        vec2 off=vec2(.375,.125);
        if(i>1)off=vec2(-.125,.375);
        c+=sampleScene(gl_FragCoord.xy+off*(i%2==0?1.:-1.));
    }
    c=c*.25+.0016;
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    c=c*(2.51*c+.03)/(c*(2.43*c+.59)+.14);
    fragColor=vec4(pow(clamp(c,0.,1.),vec3(1./2.2)),1.);
}
