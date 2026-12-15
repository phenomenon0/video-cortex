#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;
// Flaking lime plaster over lath | dimensions in mm
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-urban-lib-05-flaking-lime-plaster-over-lath
// David Hoskins hash, Narkowicz ACES fit, IQ distance formulations.
// See THIRD_PARTY_NOTICES.md. Worley cells partition the brittle finish.
#define S smoothstep
float sat(float x){return clamp(x,0.,1.);}
float hash12(vec2 p){
    vec3 q=fract(p.xyx*.1031); q+=dot(q,q.yzx+33.33);
    return fract((q.x+q.y)*q.z);
}
float n(vec2 p){
    vec2 i=floor(p),f=fract(p); f=f*f*(3.-2.*f);
    return mix(mix(hash12(i),hash12(i+vec2(1,0)),f.x),
               mix(hash12(i+vec2(0,1)),hash12(i+1.),f.x),f.y)-.5;
}
float f(vec2 p){
    mat2 m=mat2(1.8,1.1,-1.1,1.8);
    return n(p)+.54*n(m*p+7.)+.29*n(m*m*p-19.)+.16*n(m*m*m*p+3.);
}
float box(vec2 p,vec2 b){
    vec2 d=abs(p)-b;
    return length(max(d,0.))+min(max(d.x,d.y),0.);
}
float loss(vec2 p){
    vec2 q=vec2(p.x-.26*p.y,p.y);
    float a=box(q-vec2(30,29),vec2(82,56));
    float b=box(q+vec2(29,42),vec2(64,41));
    float c=length((q-vec2(-74,21))*vec2(.75,1.3))-30.;
    return min(min(a,b),c)-54.*sat(uOpen)+43.*f(p*.012+4.)+7.*f(p*.092);
}
// nearest fracture, local plate id
vec2 plate(vec2 p){
    vec2 x=p/39.,i=floor(x),r=x-i;
    float a=8.,b=8.,id=0.;
    for(int j=-1;j<=1;j++)for(int k=-1;k<=1;k++){
        vec2 g=vec2(k,j),h=i+g;
        vec2 d=g+.12+.76*vec2(hash12(h+13.),hash12(h-61.))-r;
        float l=dot(d,d);
        b=min(b,max(l,a));
        if(l<a){a=l; id=hash12(h+29.);}
    }
    return vec2(21.*(sqrt(b)-sqrt(a)),id);
}
float strip(vec2 p,out float row,out float v){
    row=floor((p.y+20.)/42.);
    v=p.y+20.-42.*(row+.5)+2.8*n(vec2(p.x*.013,row))+2.*n(vec2(row,4.));
    return 15.8+3.*n(vec2(row,9.))-abs(v)+1.45*f(p*vec2(.043,.26))+.58*n(p*.94);
}

// Short reinforcing fibres exposed where the binder has worn away.
float hair(vec2 p){
    vec2 i=floor(p/12.), q=fract(p/12.)-.5;
    float h=hash12(i+6.);
    float a=h*16.;
    q=mat2(cos(a),sin(a),-sin(a),cos(a))*q;
    q.y+=q.x*q.x*(hash12(i-2.)-.5)*2.;
    return (1.-S(.001,.013,abs(q.y)))*(1.-S(.13,.39,abs(q.x)))*S(.28,.62,h);
}
vec2 plates(vec2 p){return plate(p+vec2(f(p*.06),f(p*.071+8.))*2.8);}
float peelHeight(vec2 p,float id,float lip){
    float hinge=1.-S(-3.,26.,lip);
    return hinge*hinge*(.6+6.*id);
}
struct Sample {float z; vec3 rgb;float ao;float gloss;};
Sample surface(vec2 p){
    float d=loss(p), fine=n(p*1.65), grit=n(p*.83+7.), sand=f(p*.32);
    float stain=f(p*vec2(.016,.006)-23.);
    float row,v,e=strip(p,row,v);
    float lip=d-35.-39.*f(p*.016+15.)-10.*f(p*.067);
    if(d>0.){
        vec2 cell=plates(p);
        lip=min(lip+(cell.y-.5)*28.,d-2.);
        float lift=1.-S(0.,28.,lip);
        float crack=(1.-S(.04,.32+.36*lift,cell.x))*sat(lift+.11+stain+.26*sand);
        if(lip>0. && crack<.92){
            float patina=S(-.45,.42,stain+f(p*.038)*.36+.11*sand);
            vec3 chalk=mix(vec3(.72,.65,.51),vec3(.32,.245,.152),patina);
            chalk*=1.+.14*sand+.08*grit+.09*fine;
            float peel=peelHeight(p,cell.y,lip);
            chalk=mix(chalk,vec3(.78,.72,.61),.66*(1.-S(.2,1.65,lip)));
            float z=17.+peel+.62*f(p*.032)+.18*sand+.085*grit+.065*fine;
            return Sample(z, chalk*(1.-.78*crack),1.-.32*crack,.01);
        }
        float bevel=1.-S(0.,13.,d);
        float z=14.-12.*bevel+1.25*f(p*.071)+.49*sand+.24*grit+.16*fine;
        float lime=S(-.39,.45,f(p*.07)+.52*sand+.45*grit+.18*stain);
        vec3 earth=mix(vec3(.115,.072,.044),vec3(.39,.288,.195),lime);
        float loose=n(p*3.2);
        float pit=S(.38,.57,grit+.54*fine);
        float strand=max(hair(p),hair(p*1.21-17.));
        earth*=1.+.32*fine+.18*grit+.38*loose-.49*strand-.38*pit;
        z+=.085*loose-.25*pit+.11*strand;
        earth=mix(earth,vec3(.66,.57,.44),S(.36,.66,sand+.51*loose)*.7);
        return Sample(max(1.,z),earth,.68+.31*S(-3.,5.,-lip),.004);
    }
    // Test survival along the centreline so remnants bridge the gap.
    float gap=42.*floor((p.y+41.)/42.)-20.;
    vec2 axis=vec2(p.x+3.4*f(p*.18)+.8*grit,gap);
    float key=loss(axis)+2.+10.*f(axis*.047+22.);
    if(e<0.){
        if(key>0.) return Sample(-1.+sand+.5*grit,vec3(.26,.18,.12)*(1.+sand+.38*fine),.65,.002);
        float stud=1.-S(20.,23.,abs(p.x+19.));
        return Sample(-32.+25.*stud, mix(vec3(.022,.014,.011),vec3(.27,.14,.073),stud)*(.95+.32*sand),.83,.003);
    }
    float id=hash12(vec2(row,37.));
    float y=v+3.*n(vec2(p.x*.009,row+73.))+1.4*f(p*vec2(.018,.047));
    vec2 knot=vec2((p.x-54.-210.*(id-.5))*.53,v-5.);
    y+=knot.y*1.32*exp(-.008*dot(knot,knot));
    float fibre=f(vec2(p.x*.04,y*.81+row*39.));
    float split=S(.34,.64,fibre+.2*grit);
    float wear=f(p*.055)+.48*sand+.4*grit;
    vec3 oak=mix(vec3(.097,.041,.019),vec3(.32,.168,.071),sat(.28+id*.54+fibre*.72));
    oak*=.84-.53*split+.16*fine+.17*n(vec2(.19*p.x,2.4*y));
    oak=mix(oak,vec3(.062,.032,.016),1.-S(1.,5.,length(knot)+sand));
    oak=mix(oak,vec3(.19,.15,.12),.24);
    float dust=S(.22,.69,wear+.45*(1.-S(0.,4.,e))+.24*S(-20.,0.,d));
    oak=mix(oak,vec3(.43,.355,.26),dust*.85);
    vec2 nail=vec2(p.x+19.+8.*(id-.5),v+9.*n(vec2(row,11.)));
    float r=box(nail,vec2(1.25,.94))+1.18+.39*grit+.19*fine;
    oak*=1.-.61*(1.-S(2.,9.,r+2.*sand));
    if(r<3.)return Sample(.25+.97*(1.-S(2.32,3.,r))+.14*grit+.09*fine,mix(vec3(.028,.021,.016),vec3(.22,.068,.017),S(.06,.47,sand+.55*grit)),.85,.088);
    return Sample(.42*fibre-.65*split+.12*fine+.17*grit-2.7*(1.-S(0.,2.,e)),oak,.54+.45*S(0.,15.,-d),.016);
}
float shadow(vec2 p,float z,vec3 L){
    float sh=1.;
    if(z< -5.)return .09;
    // Seek blockers in relief, broadening the penumbra with distance.
    for(int i=1;i<=28;i++){
        float h=.38*float(i)+.018*float(i*i);
        if(z+h>24.)break;
        vec2 q=p+h*L.xy/L.z;
        float d=loss(q);
        float b=min(14.,d+1.);
        if(d>0.){
            float edge=d-35.-39.*f(q*.016+15.)-10.*f(q*.067);
            if(edge> -14.){
                float id=plates(q).y;
                edge=min(edge+(id-.5)*28.,d-2.);
                float top=17.+peelHeight(q,id,edge)+.62*f(q*.032);
                b=max(b,min(top,z+h+.36+.48*edge));
            }
        }else{
            float row,v;
            b=min(0.,strip(q,row,v));
        }
        float w=.32+.24*h/L.z;
        sh=min(sh,1.-S(-w,w,b-z-h-.36));
        if(sh<.005)break;
    }
    return sh;
}
void main(){
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    float span=uCamMode==1?129.:346.;
    vec2 p=uv*span+(uCamMode==1?vec2(-88.-52.*sat(uOpen),17.):vec2(0));
    float t=6.2831853*fract(uTime/3.);
    vec3 lamp=vec3(280.*cos(t),181.+72.*sin(t),165.);
    if(uLightMode==2)lamp=vec3(-375.,155.+190.*sin(t),104.);
    if(uLightMode==3)lamp=vec3(300.,220.*cos(t),76.);
    Sample a=surface(p);
    float eps=max(.16,.63*span/uResolution.y);
    vec2 dx=vec2(eps,0);
    vec3 N=normalize(vec3(surface(p-dx).z-surface(p+dx).z,surface(p-dx.yx).z-surface(p+dx.yx).z,2.*eps));
    vec3 ray=lamp-vec3(p*.72,a.z);
    vec3 L=normalize(ray);
    float sh=shadow(p,a.z,L);
    float power=1.68*98000./(90000.+dot(ray,ray));
    vec3 fill=vec3(.173,.202,.251)*a.ao*(.82+.18*N.y);
    float spec=pow(max(0.,dot(N,normalize(L+vec3(0,0,1)))),24.)*a.gloss;
    vec3 c=fill*a.rgb+vec3(1.1,.96,.79)*power*sh*(a.rgb*max(0.,dot(N,L))+spec);
    if(uLightMode==3){
        // Light admitted from behind the open bay, stopped by the stud.
        float bay=S(21.,25.,abs(p.x+19.));
        float slit=1.-S(-30.,-10.,a.z);
        c+=vec3(.28,.34,.42)*bay*slit*(.7+.26*sin(t+.009*p.x));
    }
    c+=.003;
    c=clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.);
    if(uLightMode==1)c=vec3(dot(c,vec3(.213,.715,.072)));
    fragColor=vec4(pow(c,vec3(1./2.2)),1.);
}
